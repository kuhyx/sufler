import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:phone_claude/phone_claude.dart' show AnsweredBy;
import 'package:sufler/assist/assist_error.dart';
import 'package:sufler/assist/fallback_assistant.dart';
import 'package:sufler/assist/pc_link.dart';
import 'package:sufler/model/script.dart';
import 'package:sufler/storage/library.dart';
import 'package:sufler/storage/line_edits.dart';
import 'package:sufler/storage/pending_asks.dart';
import 'package:sufler/storage/prefs.dart';

/// Shown while a question waits for the PC.
const String offlineAskMessage = 'PC offline — wyślę, gdy będzie dostępny';

/// How often a question is re-sent after the PC came back and failed again.
const int askAttempts = 5;

/// One "Zapytaj Claude" request about [selection] in line [index]. It runs
/// on its own, not tied to the sheet that started it: while the PC is
/// offline it waits for [PcLink.back], and the answer is saved as a note on
/// the line whenever it arrives ([onSaved] gets the prefs then). A question
/// is stored under `asks/<id>` the moment it is asked and dropped once
/// answered or refused by the PC, so an app restart never loses it
/// (`RehearsalAssist.load` asks the stored ones again). There is one open
/// Ask per question: asking it again returns that one and retries it at once.
class Ask extends ChangeNotifier {
  /// Sends the question at once, or retries the open one.
  factory({
    required PcLink link,
    required ScriptLibrary library,
    required Script script,
    required int index,
    required String selection,
    ValueChanged<RehearsalPrefs>? onSaved,
    bool saved = false,
  }) {
    final open = _open[link] ??= {};
    final key = '${script.id}/$index/$selection';
    var ask = open[key];
    if (ask == null) {
      ask = open[key] = Ask._(
        link: link,
        library: library,
        script: script,
        index: index,
        selection: selection,
        saved: saved,
      );
      unawaited(
        ask._run().whenComplete(() => open.removeWhere((k, _) => k == key)),
      );
    } else if (!(ask._wake?.isCompleted ?? true)) {
      ask._wake!.complete();
    }
    if (onSaved != null) ask._onSaved.add(onSaved);
    return ask;
  }

  new _({
    required this.link,
    required this.library,
    required this.script,
    required this.index,
    required this.selection,
    required this.saved,
  });

  static final _open = Expando<Map<String, Ask>>();

  /// The PC side.
  final PcLink link;

  /// Where the note is saved.
  final ScriptLibrary library;

  /// The script asked about.
  final Script script;

  /// The line asked about.
  final int index;

  /// The words asked about.
  final String selection;

  /// Already stored under `asks/<id>` (asked again after a restart).
  final bool saved;

  /// Called with the prefs once the note is saved.
  final _onSaved = <ValueChanged<RehearsalPrefs>>[];

  /// Completed by asking again, to end a wait early.
  Completer<void>? _wake;

  /// Waiting for the PC to come back.
  bool offline = false;

  /// The explanation, once it arrived.
  String? answer;

  /// Why it failed for good, if it did.
  String? error;

  /// Who answered, when it was the phone that could be asked.
  AnsweredBy? by;

  /// Whether [error] is the phone's own, with what to do about it.
  bool fromPhone = false;

  /// Why it is still waiting, when there is more to say than "PC offline".
  String? reason;

  void _state({bool offline = false, String? error, String? reason}) {
    this.offline = offline;
    this.reason = reason;
    this.error = error;
    notifyListeners();
  }

  Future<void> _run() async {
    final pending = (index: index, selection: selection);
    if (!saved) await library.savePendingAsk(script.id, pending);
    final assistant = link.assistant;
    // A question already sent is settled there first, whatever became of
    // claude-phone since.
    if (assistant is FallbackAssistant &&
        (await assistant.hasPhone() ||
            await assistant.wasSent(script, index, selection))) {
      return await _sendWithPhone(pending, assistant);
    }
    await _sendToPc(pending);
  }

  Future<void> _sendToPc(PendingAsk pending) async {
    for (var i = 0; i < askAttempts; i++) {
      if (link.online == false) {
        _state(offline: true);
        await link.back;
        _state();
      }
      try {
        final text = await link.assistant.explain(
          script: script,
          index: index,
          selection: selection,
        );
        return await _save(pending, text);
      } on Object catch (e) {
        // Online and still failing: the PC's own error, not a lost link.
        if (link.online ?? false) {
          await library.dropPendingAsk(script.id, pending);
          return _state(error: '$e');
        }
        link.lost();
      }
    }
    _state(error: 'PC nie odpowiada');
  }

  /// Saves the note; [done] runs only once the question is no longer stored.
  Future<void> _save(
    PendingAsk pending,
    String text, {
    AnsweredBy? from,
    Future<void> Function()? done,
  }) async {
    final note = LineNote(
      about: selection,
      text: text,
      by: from == null || from == AnsweredBy.desktop ? null : from.name,
    );
    final prefs = saved
        ? await library.addNoteOnce(script.id, index, note)
        : await library.addNote(script.id, index, note);
    await library.dropPendingAsk(script.id, pending);
    await done?.call();
    answer = text;
    by = from;
    _state();
    for (final tell in _onSaved) {
      tell(prefs);
    }
  }

  /// With claude-phone here nothing waits for the PC: an offline PC is
  /// skipped, and only a question the PC may have run waits for it.
  Future<void> _sendWithPhone(
    PendingAsk pending,
    FallbackAssistant assistant,
  ) async {
    while (true) {
      try {
        final got = await assistant.explainBy(
          script: script,
          index: index,
          selection: selection,
          pcOffline: link.online == false,
        );
        return await _save(pending, got.text, from: got.by, done: got.done);
      } on PcMayHaveRun catch (e) {
        _state(offline: true, reason: e.message);
        await _pause(Future<void>.delayed(assistant.retryWait));
      } on PhoneFailed catch (e) {
        if (!await assistant.hasPhone()) {
          return await _sendToPc(pending);
        }
        if (e.mayStillRun) {
          // Kept: the same id joins the run that may still be going.
          _state(offline: true, reason: e.message);
          await _pause(Future<void>.delayed(assistant.retryWait));
        } else if (e.pcRefused) {
          await library.dropPendingAsk(script.id, pending);
          fromPhone = true;
          return _state(error: e.message);
        } else {
          // Kept: asked again when the PC is back, or after a restart.
          link.lost();
          _state(offline: true, reason: '$offlineAskMessage. ${e.message}');
          await _pause(link.back);
        }
      } on Object catch (e) {
        await library.dropPendingAsk(script.id, pending);
        return _state(error: '$e');
      }
      // A re-parse moved or removed the question while it waited.
      if (!(await library.pendingAsks(script.id)).contains(pending)) {
        return _state(error: 'Tekst się zmienił — zapytaj ponownie.');
      }
      _state();
    }
  }

  /// Waits for [wait], or less when the question is asked again.
  Future<void> _pause(Future<void> wait) {
    final wake = _wake = Completer<void>();
    return Future.any([wait, wake.future]);
  }
}
