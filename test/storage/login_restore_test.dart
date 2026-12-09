import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show LoginMirrorResult;
import 'package:flutter_test/flutter_test.dart';
import 'package:sufler/storage/login_restore.dart';

void main() {
  late List<String> calls;
  late List<LoginMirrorResult> results;
  var wasAsked = false;

  Future<LoginMirrorResult> run() => restoreSyncLogin(
    sync: () async {
      calls.add('sync');
      return results.removeAt(0);
    },
    asked: () async => wasAsked,
    markAsked: () async {
      wasAsked = true;
      calls.add('mark');
    },
    ask: () async => calls.add('ask'),
  );

  setUp(() {
    calls = [];
    wasAsked = false;
  });

  test('restored or synced: no question', () async {
    results = [LoginMirrorResult.restored];
    expect(await run(), LoginMirrorResult.restored);
    expect(calls, ['sync']);
  });

  test('disabled (not Android): no question', () async {
    results = [LoginMirrorResult.disabled];
    expect(await run(), LoginMirrorResult.disabled);
    expect(calls, ['sync']);
  });

  test('unavailable: asks once, then syncs again with the access', () async {
    results = [LoginMirrorResult.unavailable, LoginMirrorResult.restored];
    expect(await run(), LoginMirrorResult.restored);
    expect(calls, ['sync', 'mark', 'ask', 'sync']);
  });

  test('unavailable and declined stays unavailable', () async {
    results = [LoginMirrorResult.unavailable, LoginMirrorResult.unavailable];
    expect(await run(), LoginMirrorResult.unavailable);
  });

  test('unavailable but already asked: does not ask again', () async {
    wasAsked = true;
    results = [LoginMirrorResult.unavailable];
    expect(await run(), LoginMirrorResult.unavailable);
    expect(calls, ['sync']);
  });

  group('adoptLegacyCredentials', () {
    late Map<String, String> keystore;

    Future<bool> adopt() => adoptLegacyCredentials(
      legacyKey: 'old',
      current: 'new',
      read: (k) async => keystore[k],
      write: (k, v) async => keystore[k] = v,
      delete: (k) async => keystore.remove(k),
    );

    test('moves an older session to the shared key', () async {
      keystore = {'old': 'blob'};
      expect(await adopt(), isTrue);
      expect(keystore, {'new': 'blob'});
    });

    test('never replaces a session under the shared key', () async {
      keystore = {'old': 'blob', 'new': 'fresh'};
      expect(await adopt(), isFalse);
      expect(keystore, {'new': 'fresh'});
    });

    test('nothing to move', () async {
      keystore = {'new': 'fresh'};
      expect(await adopt(), isFalse);
      expect(keystore, {'new': 'fresh'});
    });
  });
}
