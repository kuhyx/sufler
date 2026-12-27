/// The phone's assistant: requests to the PC through Firebase RTDB.
///
/// The phone cannot reach the PC's loopback service, so it PUTs
/// `sufler/requests/{rid}` `{kind, payload, deviceId, ts}` and polls
/// `sufler/results/{rid}` until the PC worker (`tts/sufler_tts/relay/`)
/// answers `{ok, text | audioB64 | error}`, then deletes the result
/// (DOCS-relay.md). Both are sealed with the shared e2e key
/// (`relay_seal.dart`); without the key nothing is sent. Polling, not a
/// stream: one small GET a second for a request in flight is cheaper than
/// porting tutor's SSE client.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:sufler/assist/assist_error.dart';
import 'package:sufler/assist/assist_payload.dart';
import 'package:sufler/assist/assistant.dart';
import 'package:sufler/assist/pc_session.dart';
import 'package:sufler/assist/presence_poll.dart';
import 'package:sufler/assist/relay_seal.dart';
import 'package:sufler/assist/rtdb_client.dart';
import 'package:sufler/model/json.dart';
import 'package:sufler/model/script.dart';

/// RTDB root of everything sufler writes.
const relayRoot = 'sufler';

/// A presence beat older than this (server time) means the PC is gone.
const presenceStale = Duration(seconds: 75);

final Random _random = Random.secure();
const _alphabet =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

/// A fresh 22-character url-safe request id (~131 random bits).
String newRequestId() => String.fromCharCodes([
  for (var i = 0; i < 22; i++)
    _alphabet.codeUnitAt(_random.nextInt(_alphabet.length)),
]);

/// Explain and re-render through the PC, from anywhere with internet.
class RelayAssistant implements Assistant {
  /// Creates the assistant.
  new({
    required this.rtdb,
    required this.deviceId,
    required this.session,
    required this.sealer,
    this.pollEvery = const Duration(seconds: 1),
    this.explainTimeout = const Duration(seconds: 150),
    this.renderTimeout = const Duration(seconds: 180),
    this.presenceEvery = const Duration(seconds: 20),
    this.claimWindow = const Duration(seconds: 10),
    this.callTimeout = const Duration(seconds: 15),
  });

  /// REST client rooted at the database URL.
  final RtdbClient rtdb;

  /// This install's persisted uuid (`device_id.dart`).
  final Future<String> Function() deviceId;

  /// The Firebase session; signed out means no relay.
  final PcSession session;

  /// The e2e sealer; null while locked (then nothing is sent).
  final Future<RelaySealer?> Function() sealer;

  /// How often a pending result is polled.
  final Duration pollEvery;

  /// Give up on an explanation after this long (Claude has 90 s on the PC).
  final Duration explainTimeout;

  /// Give up on a clip after this long (a cold engine loads the model).
  final Duration renderTimeout;

  /// How often [pcOnline] checks the PC's beat.
  final Duration presenceEvery;

  /// How long [explainTracked] lets the PC claim a request before it takes
  /// the request back.
  final Duration claimWindow;

  /// How long one database call of [explainTracked] or [withdraw] may take:
  /// on a dead connection the phone answers instead.
  final Duration callTimeout;

  Future<bool> _ensureSession() async =>
      await session.signedIn() || await session.signIn();

  /// Sends one request and waits for its result; null on timeout.
  /// Throws [RelayLocked] without sending anything when there is no key.
  Future<Json?> _ask(String kind, Json payload, Duration timeout) async {
    final seal = await sealer();
    if (seal == null) throw const RelayLocked();
    final rid = newRequestId();
    final requestPath = '$relayRoot/requests/$rid';
    final resultPath = '$relayRoot/results/$rid';
    await rtdb.put(
      requestPath,
      await seal.sealRequest(requestPath, {
        'kind': kind,
        // A string: RTDB drops nulls and empty lists inside objects.
        'payload': jsonEncode(payload),
        'deviceId': await deviceId(),
        'ts': serverTime,
      }),
    );
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(pollEvery);
      final result = await rtdb.get(resultPath);
      if (result is Map<String, Object?>) {
        try {
          await rtdb.delete(resultPath);
        } on RtdbError {
          // The PC's GC removes it after 24 h.
        }
        try {
          return await seal.open(resultPath, result);
        } on FormatException {
          // Tampered, or sealed with another key: never shown as is.
          return const {'ok': false, 'error': 'nieczytelna odpowiedź'};
        }
      }
    }
    // Withdrawn, so a PC that comes back later spends nothing on it.
    try {
      await rtdb.delete('$relayRoot/requests/$rid');
    } on RtdbError {
      // The PC's 10-minute staleness rule drops it anyway.
    }
    return null;
  }

  @override
  Future<String> explain({
    required Script script,
    required int index,
    required String selection,
  }) async {
    if (!await _ensureSession()) {
      throw const AssistantError(
        'Zaloguj się (Ustawienia → Połącz z PC), żeby pytać PC z telefonu.',
      );
    }
    final Json? result;
    try {
      result = await _ask(
        'explain',
        explainPayload(script, index, selection),
        explainTimeout,
      );
    } on RelayLocked {
      throw const AssistantError(
        'Szyfrowanie zablokowane: Ustawienia → Połącz z PC → kłódka.',
      );
    } on RtdbError catch (e) {
      throw AssistantError('Brak połączenia z bazą (${e.status ?? 'sieć'}).');
    } on Object {
      // A revoked or unrefreshable session (FirebaseAuthError).
      throw const AssistantError('Sesja wygasła: Ustawienia → Połącz z PC.');
    }
    if (result == null) {
      throw const AssistantError('PC nie odpowiada — czy jest włączony?');
    }
    if (result case {'ok': true, 'text': final String text}) return text;
    throw AssistantError('PC nie wyjaśnił: ${result['error'] ?? 'błąd'}');
  }

  /// Whether a question can be sent now: signed in, unlocked, a fresh beat.
  Future<bool> ready() async {
    try {
      return await sealer() != null && await _call(_probe());
    } on Object {
      return false;
    }
  }

  /// Takes request [rid] back. True only when the PC never ran it and now
  /// never will; false when it may have, or when that cannot be told.
  /// With [landed] (the request is known to have arrived) a request and
  /// result both gone throw [PcAnswerLost]: the PC ran it and cleaned up.
  Future<bool> withdraw(String rid, {bool landed = false}) async {
    try {
      return await _withdraw(rid, landed: landed);
    } on PcAnswerLost {
      rethrow;
    } on Object {
      return false;
    }
  }

  Future<bool> _withdraw(String rid, {required bool landed}) async {
    final requestPath = '$relayRoot/requests/$rid';
    // A worker before version 2 runs requests without claiming them.
    final workers = await _call(rtdb.get('$relayRoot/presence'));
    if (workers is Map &&
        workers.values.any(
          (w) => w is! Map || (int.tryParse('${w['version']}') ?? 0) < 2,
        )) {
      return false;
    }
    var (request, etag) = await _call(rtdb.getTagged(requestPath));
    if (request == null) {
      if (landed && await _call(rtdb.get('$relayRoot/results/$rid')) == null) {
        throw const PcAnswerLost();
      }
      if (!await _bar(rid)) return false;
      (request, etag) = await _call(rtdb.getTagged(requestPath));
      // Still not there, and no answer took the bar's place meanwhile.
      if (request == null) {
        return _isBar(await _call(rtdb.get('$relayRoot/results/$rid')));
      }
    }
    if (request is Map && request['claimed'] != null) return false;
    return await _call(rtdb.deleteIfMatch(requestPath, etag));
  }

  /// Puts a bar in the place of request [rid]'s result, for a sending that
  /// may still be on its way: the PC never runs a request that has a result.
  /// False when an answer is there.
  Future<bool> _bar(String rid) async {
    final resultPath = '$relayRoot/results/$rid';
    final (result, etag) = await _call(rtdb.getTagged(resultPath));
    if (result != null) return _isBar(result);
    return await _call(
      rtdb.putIfMatch(resultPath, {'withdrawn': true, 'at': serverTime}, etag),
    );
  }

  static bool _isBar(Object? result) =>
      result is Map && result['withdrawn'] == true;

  Future<T> _call<T>(Future<T> call) => call.timeout(callTimeout);

  /// [explain] as request [rid], safe to fall back from: throws
  /// [PcUnavailable] only when asking elsewhere cannot run it twice, else
  /// [PcMayHaveRun]. With [send] false the request was sent earlier and is
  /// only waited for. The result stays until [consume], so an app killed
  /// before saving the answer reads it again.
  Future<String> explainTracked(
    Json payload, {
    required String rid,
    required bool send,
    bool landed = false,
    Future<void> Function()? onLanded,
  }) async {
    var arrived = landed;
    final requestPath = '$relayRoot/requests/$rid';
    final resultPath = '$relayRoot/results/$rid';
    const silent = 'PC nie odpowiada.';
    const unsure = 'PC mógł już przyjąć pytanie — czekam na jego odpowiedź.';
    RelaySealer? seal;
    try {
      if (await _ensureSession()) seal = await sealer();
    } on Object {
      seal = null;
    }
    if (seal == null) {
      if (send) throw const PcUnavailable(silent);
      throw const PcMayHaveRun('$unsure Sprawdź Ustawienia → Połącz z PC.');
    }
    if (send) {
      try {
        final sealed = await seal.sealRequest(requestPath, {
          'kind': 'explain',
          'payload': jsonEncode(payload),
          'deviceId': await deviceId(),
          'ts': serverTime,
        });
        await _call(rtdb.put(requestPath, sealed));
      } on Object {
        // The write may have landed even though its reply did not.
        if (await withdraw(rid)) throw const PcUnavailable(silent);
        throw const PcMayHaveRun(unsure);
      }
      arrived = true;
      await onLanded?.call();
    }
    final deadline = DateTime.now().add(explainTimeout);
    var takeBack = DateTime.now().add(send ? claimWindow : Duration.zero);
    var wait = send;
    while (true) {
      if (wait) await Future<void>.delayed(pollEvery);
      wait = true;
      Object? result;
      try {
        result = await _call(rtdb.get(resultPath));
      } on Object {
        result = null; // Offline for a moment: poll again.
      }
      if (result is Map<String, Object?> && !_isBar(result)) {
        final Json opened;
        try {
          opened = await seal.open(resultPath, result);
        } on FormatException {
          throw const AssistantError('PC nie wyjaśnił: nieczytelna odpowiedź');
        }
        if (opened case {'ok': true, 'text': final String text}) return text;
        throw PcUnavailable(
          'PC nie wyjaśnił: ${opened['error'] ?? 'błąd'}',
          answered: opened['error'] != 'expired',
        );
      }
      final late = !DateTime.now().isBefore(deadline);
      if (late || !DateTime.now().isBefore(takeBack)) {
        if (await withdraw(rid, landed: arrived)) {
          throw const PcUnavailable(silent);
        }
        if (late) throw const PcMayHaveRun(unsure);
        takeBack = DateTime.now().add(claimWindow);
      }
    }
  }

  /// Drops the answered request [rid]'s result, once its note is saved.
  Future<void> consume(String rid) async {
    try {
      await rtdb.delete('$relayRoot/results/$rid');
    } on Object {
      // The PC's GC removes it after 24 h.
    }
  }

  @override
  Future<Uint8List?> renderLine({
    required Script script,
    required int index,
  }) async {
    try {
      if (!await _ensureSession()) return null;
      final result = await _ask(
        'render_line',
        renderLinePayload(script, index),
        renderTimeout,
      );
      if (result case {'ok': true, 'audioB64': final String b64}) {
        return base64Decode(b64);
      }
    } on Object {
      // Network, auth or a malformed answer: no clip, the old one stays.
    }
    return null;
  }

  /// Whether the PC beat within [presenceStale], judged on server time:
  /// the phone PUTs a server timestamp and compares the beat with that.
  Future<bool> _probe() async {
    if (!await session.signedIn()) return false;
    final now = await rtdb.put(
      '$relayRoot/clients/${await deviceId()}/seen',
      serverTime,
    );
    final workers = await rtdb.get('$relayRoot/presence');
    if (now is! int || workers is! Map) return false;
    return workers.values.any(
      (w) =>
          w is Map &&
          w['beat'] is int &&
          now - (w['beat'] as int) < presenceStale.inMilliseconds,
    );
  }

  /// Checks presence now (tests; a UI "retry"), outside the timer.
  Future<void> checkPresenceNow() => _presence.refresh();

  late final PresenceFeed _presence = PresenceFeed(_probe, presenceEvery);

  @override
  Stream<bool> get pcOnline => _presence.stream;
}

/// No e2e key on this phone (no passphrase, a wrong one, or no header yet).
class RelayLocked implements Exception {
  /// Creates the error.
  const new();
}
