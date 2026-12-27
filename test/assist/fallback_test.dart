import 'dart:async';

import 'package:crdt_sync/crdt_sync.dart' show E2eCipher;
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:phone_claude/phone_claude.dart';
import 'package:phone_claude/testing.dart';
import 'package:sufler/anki/sufler_cards.dart';
import 'package:sufler/assist/ask.dart';
import 'package:sufler/assist/assist_error.dart';
import 'package:sufler/assist/fallback_assistant.dart';
import 'package:sufler/assist/pc_link.dart';
import 'package:sufler/assist/pc_session.dart';
import 'package:sufler/assist/relay_assistant.dart';
import 'package:sufler/assist/relay_seal.dart';
import 'package:sufler/assist/rtdb_client.dart';
import 'package:sufler/model/json.dart';
import 'package:sufler/model/line_note.dart';
import 'package:sufler/model/role.dart';
import 'package:sufler/model/script.dart';
import 'package:sufler/storage/idb_store.dart';
import 'package:sufler/storage/library.dart';
import 'package:sufler/storage/line_edits.dart';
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

  _Fallback build() => _Fallback(
    online = StreamController<bool>.broadcast(),
    relay: relay,
    store: store,
    phone: phone,
  );

  setUp(() async {
    db = FakeRtdb();
    phone = FakePhoneClaude(answer: const PhoneAnswer(text: 'z telefonu'));
    store = IdbStore(idbFactoryMemory, dbName: 'fallback-${databases++}');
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
      sealer: () async => _sealer,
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
    while (!await done()) {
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

  test('the PC answers and the phone is never asked', () async {
    presence();
    pcAnswers({'ok': true, 'text': 'z PC'});
    final a = ask();
    await until(() => a.answer != null);
    expect(a.answer, 'z PC');
    expect(a.by, AnsweredBy.desktop);
    expect((await notes()).single.by, isNull);
    expect(phone.asks, isEmpty);
    await until(() async => (await stored()).isEmpty);
    expect(await library.pendingAsks(script.id), isEmpty);
  });

  test('a PC with no beat is not sent to: the phone answers', () async {
    final a = ask();
    await until(() => a.answer != null);
    expect(a.answer, 'z telefonu');
    expect(a.by, AnsweredBy.phoneClaude);
    expect((await notes()).single.by, 'phoneClaude');
    expect(sent(), isEmpty);
    final asked = phone.asks.single;
    expect(asked.engine, PhoneEngine.auto);
    expect(asked.local, isNotNull);
    expect(asked.prompt, contains(_selection));
  });

  test('a silent PC loses the request before the phone is asked', () async {
    presence();
    String? atAsk;
    phone.onAsk = (_) {
      atAsk = '${db.read('sufler/requests')}';
      return phone.answer;
    };
    final a = ask();
    await until(() => a.answer != null);
    expect(a.by, AnsweredBy.phoneClaude);
    expect(sent(), hasLength(1));
    expect(atAsk, 'null');
  });

  test('a claimed request waits for the PC, not the phone', () async {
    presence();
    pcClaims();
    final a = ask();
    await until(() => a.reason != null);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(phone.asks, isEmpty);
    expect(a.answer, isNull);
    await pcAnswer(requestPath(), {'ok': true, 'text': 'z PC'});
    await until(() => a.answer != null);
    expect(a.by, AnsweredBy.desktop);
    expect(sent(), hasLength(1));
    expect(phone.asks, isEmpty);
  });

  test('a claim that lands during the withdrawal wins', () async {
    presence();
    var claimed = false;
    db.beforeWrite = (path) {
      // Stored already: this write is the withdrawal, not the sending.
      if (!claimed &&
          path.startsWith('sufler/requests/') &&
          db.read(path) != null) {
        claimed = true;
        db.write('$path/claimed', 'pc');
      }
    };
    final a = ask();
    await until(() => a.reason != null);
    expect(claimed, isTrue);
    expect(phone.asks, isEmpty);
    await pcAnswer(requestPath(), {'ok': true, 'text': 'z PC'});
    await until(() => a.answer != null);
    expect(a.by, AnsweredBy.desktop);
  });

  test('an old PC service cannot be withdrawn from', () async {
    presence(version: '1');
    final a = ask();
    await until(() => a.reason != null);
    expect(phone.asks, isEmpty);
    await pcAnswer(requestPath(), {'ok': true, 'text': 'z PC'});
    await until(() => a.answer != null);
    expect(phone.asks, isEmpty);
  });

  test("the PC's own error falls back to the phone", () async {
    presence();
    pcAnswers({'ok': false, 'error': 'przerwane na PC'});
    final a = ask();
    await until(() => a.answer != null);
    expect(a.by, AnsweredBy.phoneClaude);
  });

  test('the small model is marked, in the note and in Anki', () async {
    phone.answer = const PhoneAnswer(text: 'małe', engine: 'local');
    final a = ask();
    await until(() => a.answer != null);
    expect(a.by, AnsweredBy.phoneModel);
    final note = (await notes()).single;
    expect(note.by, 'phoneModel');
    expect(LineNote.fromJson(note.toJson()).by, 'phoneModel');
    final deck = buildDeck(script, {
      for (final c in script.characters) Role.character(c.id),
    }, notes: (await library.loadPrefs(script.id)).notes);
    expect(deck.cards.map((c) => c.back).join(), contains('sprawdź'));
  });

  test('the PC refused and the phone fails: said, and dropped', () async {
    presence();
    pcAnswers({'ok': false, 'error': 'claude nie działa'});
    phone.onAsk = (_) => throw const PhoneClaudeException('not_logged_in');
    final a = ask();
    online.add(true);
    await until(() => a.error != null);
    expect(a.fromPhone, isTrue);
    expect(a.error, contains('zaloguj'));
    expect(await library.pendingAsks(script.id), isEmpty);
    expect(await stored(), isEmpty);
    expect(await notes(), isEmpty);
  });

  test('offline and the phone fails: kept until the PC is back', () async {
    phone.onAsk = (_) => throw const PhoneClaudeException('offline');
    final a = ask();
    await until(() => a.reason != null);
    expect(a.reason, contains('internetu'));
    expect(await library.pendingAsks(script.id), hasLength(1));
    presence();
    pcAnswers({'ok': true, 'text': 'z PC'});
    online.add(true);
    await until(() => a.answer != null);
    expect(a.by, AnsweredBy.desktop);
    expect(phone.asks, hasLength(1));
  });

  test('the PC coming back neither resends nor doubles the note', () async {
    final a = ask();
    await until(() => a.answer != null);
    presence();
    online.add(true);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(sent(), isEmpty);
    expect(phone.asks, hasLength(1));
    expect(await notes(), hasLength(1));
  });

  test('without claude-phone nothing changes', () async {
    phone.error = const PhoneClaudeException('not_installed');
    presence();
    pcAnswers({'ok': true, 'text': 'z PC'});
    final a = ask();
    await until(() => a.answer != null);
    expect(a.by, isNull);
    expect(phone.asks, isEmpty);
    expect(await stored(), isEmpty);
  });

  Future<Explanation> explain() => assistant.explainBy(
    script: script,
    index: _index,
    selection: _selection,
    pcOffline: false,
  );

  test('one question asked twice at once runs once', () async {
    final both = await Future.wait([explain(), explain()]);
    expect(both.first.text, both.last.text);
    expect(phone.asks, hasLength(1));
  });

  test('after a restart the sent request is read, not sent again', () async {
    presence();
    pcClaims();
    await expectLater(explain(), throwsA(isA<PcMayHaveRun>()));
    final path = requestPath();
    await pcAnswer(path, {'ok': true, 'text': 'z PC'});
    assistant = build();
    final got = await explain();
    expect(got.text, 'z PC');
    expect(sent(), hasLength(1));
    // Not saved yet, so a second restart reads it again.
    expect((await explain()).text, 'z PC');
    await got.done();
    expect(await stored(), isEmpty);
    expect(db.read(path.replaceFirst('requests', 'results')), isNull);
  });

  /// Every sending is lost on the way; returns where each was going.
  List<String> sendingsLost() {
    final late = <String>[];
    db.dropPut = (path) {
      if (!path.startsWith('sufler/requests/')) return false;
      late.add(path);
      return true;
    };
    return late;
  }

  test('a sending that lands after the withdrawal is never run', () async {
    presence();
    final late = sendingsLost();
    final a = ask();
    await until(() => a.answer != null);
    expect(a.by, AnsweredBy.phoneClaude);
    // The PC runs no request that has a result (worker.py `handle`).
    final result = db.read(late.single.replaceFirst('requests', 'results'));
    expect(result, {'withdrawn': true, 'at': db.serverMs});
  });

  test('a sending that lands during the withdrawal is taken back', () async {
    presence();
    final late = sendingsLost();
    db.onPut = (path, _) {
      if (path.startsWith('sufler/results/')) {
        db.write(late.single, {'kind': 'explain'});
      }
    };
    final a = ask();
    await until(() => a.answer != null);
    expect(a.by, AnsweredBy.phoneClaude);
    expect(db.read('sufler/requests'), isNull);
  });

  test("the phone's answer outlives a restart before it is saved", () async {
    await explain();
    assistant = build();
    phone.error = const PhoneClaudeException('not_installed');
    presence();
    final a = ask(saved: true);
    await until(() => a.answer != null);
    expect(a.answer, 'z telefonu');
    expect((await notes()).single.by, 'phoneClaude');
    expect(phone.asks, hasLength(1));
    expect(sent(), isEmpty);
    expect(await stored(), isEmpty);
  });

  test('a restart right after the note was saved adds no second', () async {
    await explain();
    await library.addNote(
      script.id,
      _index,
      const LineNote(about: _selection, text: 'z telefonu', by: 'phoneClaude'),
    );
    assistant = build();
    final a = ask(saved: true);
    await until(() => a.answer != null);
    expect(await notes(), hasLength(1));
    expect(phone.asks, hasLength(1));
  });

  test('claude-phone gone: the sent request is awaited, not resent', () async {
    presence();
    pcClaims();
    await expectLater(explain(), throwsA(isA<PcMayHaveRun>()));
    phone.error = const PhoneClaudeException('not_installed');
    assistant = build();
    await library.savePendingAsk(script.id, (
      index: _index,
      selection: _selection,
    ));
    final a = ask(saved: true);
    await until(() => a.reason != null);
    await pcAnswer(requestPath(), {'ok': true, 'text': 'z PC'});
    await until(() => a.answer != null);
    expect(sent(), hasLength(1));
  });

  test('claude-phone gone and the request unread: the PC is asked', () async {
    presence();
    await store.rememberSentAsk(script.id, '$_index/$_selection', {
      'rid': 'r' * 22,
    });
    phone.error = const PhoneClaudeException('not_installed');
    pcAnswers({'ok': true, 'text': 'z PC'});
    final a = ask(saved: true);
    await until(() => a.answer != null);
    expect(a.answer, 'z PC');
    expect(await stored(), isEmpty);
  });

  for (final code in ['disconnected', 'timeout']) {
    test('after $code the phone is asked again under the same id', () async {
      phone.onAsk = (_) => throw PhoneClaudeException(code);
      await expectLater(explain(), throwsA(isA<PhoneFailed>()));
      phone.onAsk = null;
      assistant = build();
      presence();
      await explain();
      expect(phone.asks.last.id, phone.asks.first.id);
      expect(sent(), isEmpty);
    });
  }

  test('a failure that ended the run forgets the id', () async {
    phone.onAsk = (_) => throw const PhoneClaudeException('model_error');
    await expectLater(explain(), throwsA(isA<PhoneFailed>()));
    expect(await stored(), isEmpty);
  });

  test('an empty answer is a failure', () async {
    phone.answer = const PhoneAnswer(text: ' ');
    await expectLater(explain(), throwsA(isA<PhoneFailed>()));
  });
}
