import 'dart:async';

import 'package:crdt_sync/crdt_sync.dart' show E2eCipher;
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:phone_claude/phone_claude.dart';
import 'package:phone_claude/testing.dart';
import 'package:sufler/assist/ask.dart';
import 'package:sufler/assist/assist_error.dart';
import 'package:sufler/assist/fallback_assistant.dart';
import 'package:sufler/assist/pc_link.dart';
import 'package:sufler/assist/pc_session.dart';
import 'package:sufler/assist/phone_explainer.dart';
import 'package:sufler/assist/relay_assistant.dart';
import 'package:sufler/assist/relay_seal.dart';
import 'package:sufler/assist/rtdb_client.dart';
import 'package:sufler/model/json.dart';
import 'package:sufler/model/line_note.dart';
import 'package:sufler/model/script.dart';
import 'package:sufler/storage/idb_store.dart';
import 'package:sufler/storage/library.dart';
import 'package:sufler/storage/pending_asks.dart';
import 'package:sufler/storage/sent_asks.dart';

import '../rehearsal/fixture.dart';
import 'fake_rtdb.dart';

const _index = 1;
const _selection = 'szary';
final _sealer = RelaySealer(E2eCipher(List.filled(32, 7)));

class _Session implements PcSession {
  @override
  Future<bool> signedIn() async => true;

  @override
  Future<bool> signIn() async => true;
}

/// The reachability a test sets, in place of the presence timer.
class _Fallback extends FallbackAssistant {
  new(
    this.online, {
    required super.relay,
    required super.store,
    required super.phone,
  }) : super(retryWait: const Duration(milliseconds: 10));

  final StreamController<bool> online;

  @override
  Stream<bool> get pcOnline => online.stream;
}

void main() {
  late FakeRtdb db;
  late FakePhoneClaude phone;
  late IdbStore store;
  late ScriptLibrary library;
  late RelayAssistant relay;
  late StreamController<bool> online;
  late _Fallback assistant;
  late Script script;
  var databases = 0;
  var locked = false;

  _Fallback build() => _Fallback(
    online = StreamController<bool>.broadcast(),
    relay: relay,
    store: store,
    phone: phone,
  );

  setUp(() async {
    db = FakeRtdb();
    locked = false;
    phone = FakePhoneClaude(answer: const PhoneAnswer(text: 'z telefonu'));
    store = IdbStore(idbFactoryMemory, dbName: 'review-${databases++}');
    library = ScriptLibrary(store);
    script = fixtureScript();
    await library.saveScript(script);
    relay = RelayAssistant(
      rtdb: RtdbClient(
        databaseUrl: 'https://db.example/',
        idToken: () async => 'tok',
        httpClient: db.client,
      ),
      deviceId: () async => 'dev-1',
      session: _Session(),
      sealer: () async => locked ? null : _sealer,
      pollEvery: const Duration(milliseconds: 5),
      explainTimeout: const Duration(milliseconds: 300),
      claimWindow: const Duration(milliseconds: 60),
      callTimeout: const Duration(milliseconds: 100),
    );
    assistant = build();
  });

  void presence({String version = '2'}) =>
      db.write('sufler/presence/pc', {'beat': db.serverMs, 'version': version});

  List<String> sent() => [
    for (final l in db.log)
      if (l.startsWith('PUT sufler/requests/')) l,
  ];

  Ask ask({bool saved = false}) => Ask(
    link: PcLink.of(assistant),
    library: library,
    script: script,
    index: _index,
    selection: _selection,
    saved: saved,
  );

  Future<void> until(FutureOr<bool> Function() done) async {
    final end = DateTime.now().add(const Duration(seconds: 3));
    while (!await done()) {
      if (DateTime.now().isAfter(end)) fail('never happened');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Future<List<LineNote>> notes() async =>
      (await library.loadPrefs(script.id)).notes[_index] ?? const [];

  Future<Json> stored() async =>
      await store.readJson('sent/${script.id}') ?? {};

  String requestPath() => sent().single.substring('PUT '.length);

  Future<void> pcAnswer(String path, Json answer) async {
    final resultPath = path.replaceFirst('requests', 'results');
    db
      ..write(
        resultPath,
        await _sealer.sealResult(resultPath, {...answer, 'at': db.serverMs}),
      )
      ..write(path, null);
  }

  /// The PC answers whatever is sent, with [answer].
  void pcAnswers(Json answer) => db.onPut = (path, _) {
    if (path.startsWith('sufler/requests/')) {
      unawaited(pcAnswer(path, answer));
    }
  };

  /// The PC claims whatever is sent, and says nothing yet.
  void pcClaims() => db.onPut = (path, value) {
    if (path.startsWith('sufler/requests/')) {
      db.write('$path/claimed', 'pc');
    }
  };

  Future<Explanation> explain() => assistant.explainBy(
    script: script,
    index: _index,
    selection: _selection,
    pcOffline: false,
  );

  void refuses(String code) =>
      phone.onAsk = (_) => throw PhoneClaudeException(code);

  test('asked again after the phone failed: the PC never runs it', () async {
    refuses('not_logged_in');
    final first = ask();
    await until(() => first.reason != null);
    phone.onAsk = null;
    final again = ask();
    await until(() => again.answer != null);
    presence();
    pcAnswers({'ok': true, 'text': 'z PC'});
    online.add(true);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(sent(), isEmpty);
    expect(await notes(), hasLength(1));
  });

  test('asked twice while it runs: one note', () async {
    final both = [ask(), ask()];
    await until(() => both.every((a) => a.answer != null));
    expect(await notes(), hasLength(1));
  });

  test('a silent PC and a failing phone keep the question', () async {
    presence();
    refuses('not_logged_in');
    PcLink.of(assistant);
    online.add(true);
    final a = ask();
    await until(() => a.reason != null || a.error != null);
    expect(a.error, isNull);
    expect(await library.pendingAsks(script.id), hasLength(1));
  });

  test('an answer the PC gave and cleaned up is not run again', () async {
    presence();
    pcClaims();
    await expectLater(explain(), throwsA(isA<PcMayHaveRun>()));
    // The PC answered, deleted the request and, a day on, the result.
    db.write(requestPath(), null);
    assistant = build();
    await expectLater(
      explain(),
      throwsA(
        isA<AssistantError>().having((e) => e is PcUnavailable, 'run', false),
      ),
    );
    expect(phone.asks, isEmpty);
    expect(await stored(), isEmpty);
  });

  test('a phone run that timed out is kept and asked again', () async {
    refuses('timeout');
    PcLink.of(assistant);
    online.add(true);
    final a = ask();
    await until(() => a.reason != null || a.error != null);
    expect(a.error, isNull);
    expect(await library.pendingAsks(script.id), hasLength(1));
    phone.onAsk = null;
    await until(() => a.answer != null);
    expect(phone.asks.last.id, phone.asks.first.id);
  });

  test('a phone run too old to be alive: the PC is asked first', () async {
    await store.rememberSentAsk(script.id, '$_index/$_selection', {
      'phone': 'old',
      'at': 0,
    });
    presence();
    pcAnswers({'ok': true, 'text': 'z PC'});
    expect((await explain()).by, AnsweredBy.desktop);
    expect(phone.asks, isEmpty);
    expect(phone.cancelled, ['old']);
  });

  test('an old phone run that cannot be stopped stays off the PC', () async {
    await store.rememberSentAsk(script.id, '$_index/$_selection', {
      'phone': 'old',
      'at': 0,
    });
    presence();
    phone.cancelConfirmed = false;
    expect((await explain()).by, isNot(AnsweredBy.desktop));
    expect(phone.asks.single.id, 'old');
    expect(sent(), isEmpty);
  });

  test('every phone failure says what to do', () {
    for (final code in ['limit', 'offline', 'timeout', 'model_error']) {
      expect(
        phoneFailureText(PhoneClaudeException(code)),
        anyOf(contains('spróbuj'), contains('włącz')),
        reason: code,
      );
    }
  });

  test('a sent question on a locked phone says how to unlock', () async {
    presence();
    pcClaims();
    await expectLater(explain(), throwsA(isA<PcMayHaveRun>()));
    locked = true;
    await expectLater(
      explain(),
      throwsA(
        isA<PcMayHaveRun>().having(
          (e) => e.message,
          'message',
          contains('Połącz z PC'),
        ),
      ),
    );
  });
}
