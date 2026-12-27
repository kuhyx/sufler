/// The PC first, then Claude on the phone, then the phone's small model,
/// and never one question run twice. Only explanations fall back: a voice
/// clip needs the PC's voices.
library;

import 'dart:typed_data';

import 'package:phone_claude/phone_claude.dart';
import 'package:sufler/assist/assist_error.dart';
import 'package:sufler/assist/assist_payload.dart';
import 'package:sufler/assist/assistant.dart';
import 'package:sufler/assist/phone_explainer.dart';
import 'package:sufler/assist/relay_assistant.dart';
import 'package:sufler/model/json.dart';
import 'package:sufler/model/script.dart';
import 'package:sufler/storage/sent_asks.dart';
import 'package:sufler/storage/store.dart';

/// An explanation, who gave it, and [done] to call once it is saved.
typedef Explanation = ({
  String text,
  AnsweredBy by,
  Future<void> Function() done,
});

/// [relay] with the phone behind it.
class FallbackAssistant implements Assistant {
  /// Creates it.
  new({
    required this.relay,
    required this.store,
    required this.phone,
    this.retryWait = const Duration(seconds: 5),
  });

  /// The PC.
  final RelayAssistant relay;

  /// Where the sent questions are remembered across restarts.
  final Store store;

  /// The claude-phone app.
  final PhoneClaude phone;

  /// How long to wait before looking again for an answer the PC may have.
  final Duration retryWait;

  final _running = <String, Future<Explanation>>{};

  /// Whether claude-phone is on this device.
  Future<bool> hasPhone() async {
    try {
      await phone.status();
      return true;
    } on PhoneClaudeException catch (e) {
      return e.code != PhoneClaudeException.notInstalled;
    } on Object {
      return false;
    }
  }

  /// Whether this question was sent somewhere and its answer is not saved.
  Future<bool> wasSent(Script script, int index, String selection) async =>
      await store.sentAsk(script.id, '$index/$selection') != null;

  /// Explains [selection]; [pcOffline] skips a PC known to be gone. Throws
  /// [PcMayHaveRun] (ask again later), [PhoneFailed] or [AssistantError].
  Future<Explanation> explainBy({
    required Script script,
    required int index,
    required String selection,
    required bool pcOffline,
  }) {
    final ask = '$index/$selection';
    final key = '${script.id}/$ask';
    return _running[key] ??= _explain(
      script.id,
      ask,
      explainPayload(script, index, selection),
      pcOffline: pcOffline,
    ).whenComplete(() => _running.removeWhere((k, _) => k == key));
  }

  Future<Explanation> _explain(
    String scriptId,
    String ask,
    Json payload, {
    required bool pcOffline,
  }) async {
    final entry = await store.sentAsk(scriptId, ask);
    Future<void> remember(Json? to) => store.rememberSentAsk(scriptId, ask, to);
    Future<void> forget() => remember(null);
    if (entry case {'text': final String text, 'by': final String by}) {
      return (text: text, by: AnsweredBy.values.byName(by), done: forget);
    }
    var phoneId = entry?['phone'] as String?;
    var rid = entry?['rid'] as String?;
    if (phoneId == null) {
      final send = rid == null;
      if (!send || (!pcOffline && await relay.ready())) {
        final sent = rid ??= newRequestId();
        // Before sending: a restart must find the request, not repeat it.
        if (send) await remember({'rid': sent});
        try {
          final text = await relay.explainTracked(
            payload,
            rid: sent,
            send: send,
          );
          return (
            text: text,
            by: AnsweredBy.desktop,
            done: () async {
              await forget();
              await relay.consume(sent);
            },
          );
        } on PcUnavailable {
          // Safe to ask the phone.
        } on PcMayHaveRun {
          rethrow;
        } on AssistantError {
          await forget();
          rethrow;
        }
      }
      phoneId = phoneUlid();
      await remember({'phone': phoneId});
    }
    final PhoneAnswer answer;
    try {
      answer = await explainOnPhone(phone, payload, phoneId);
    } on PhoneFailed catch (e) {
      // The same id joins a run that is still going, so it stays.
      if (!e.mayStillRun) await forget();
      rethrow;
    }
    // The phone keeps no answer: one lost here would be asked for again.
    await remember({
      'phone': phoneId,
      'text': answer.text,
      'by': answer.by.name,
    });
    return (text: answer.text, by: answer.by, done: forget);
  }

  @override
  Future<String> explain({
    required Script script,
    required int index,
    required String selection,
  }) => relay.explain(script: script, index: index, selection: selection);

  @override
  Future<Uint8List?> renderLine({required Script script, required int index}) =>
      relay.renderLine(script: script, index: index);

  @override
  Stream<bool> get pcOnline => relay.pcOnline;
}
