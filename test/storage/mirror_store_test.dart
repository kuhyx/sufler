import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sufler/storage/backup_gate.dart';
import 'package:sufler/storage/file_store.dart';
import 'package:sufler/storage/library.dart';
import 'package:sufler/storage/mirror_store.dart';
import 'package:sufler/storage/prefs.dart';
import 'package:sufler/storage/secret_mirror.dart';
import 'package:sufler/storage/store.dart';

class _Access implements BackupAccess {
  bool held = false;
  int asked = 0;

  @override
  Future<bool> granted() async => held;

  @override
  Future<void> request() async {
    asked++;
    held = true; // the user grants it on the page
  }

  @override
  Future<void> returned() async {}
}

/// A mirror that is not there (no storage access).
class _Gone implements Store {
  @override
  Future<Never> readJson(String key) => throw const FileSystemException('x');
  @override
  Future<Never> writeJson(String key, Map<String, Object?> value) =>
      throw const FileSystemException('x');
  @override
  Future<Never> readBytes(String key) => throw const FileSystemException('x');
  @override
  Future<Never> writeBytes(String key, Uint8List bytes) =>
      throw const FileSystemException('x');
  @override
  Future<Never> delete(String key) => throw const FileSystemException('x');
  @override
  Future<Never> keys(String prefix) => throw const FileSystemException('x');
}

void main() {
  late Directory tmp;
  late Directory sdcard;

  /// A fresh "install": new app dir, same sdcard.
  MirrorStore install(String name) =>
      MirrorStore(FileStore(Directory('${tmp.path}/$name')), FileStore(sdcard));

  /// An install that has synced once, as `openStorage` does at start.
  Future<MirrorStore> running(String name) async {
    final s = install(name);
    await s.sync();
    return s;
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mirror');
    sdcard = Directory('${tmp.path}/sdcard/Sufler');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('everything written lands in both, deletes too', () async {
    final s = await running('a');
    await s.writeJson('script/x', {'t': 1});
    await s.writeBytes('rec/x/1', Uint8List.fromList([1, 2]));
    final mirror = FileStore(sdcard);
    expect(await mirror.readJson('script/x'), {'t': 1});
    expect(await mirror.readBytes('rec/x/1'), [1, 2]);
    await s.delete('rec/x/1');
    expect(await mirror.readBytes('rec/x/1'), isNull);
  });

  test('a lost mirror never fails the app', () async {
    final s = MirrorStore(FileStore(Directory('${tmp.path}/a')), _Gone());
    await s.writeJson('script/x', {'t': 1});
    expect(await s.readJson('script/x'), {'t': 1});
    expect((await s.sync()).available, isFalse);
  });

  test('reinstall: scripts, progress, notes, recordings come back', () async {
    final lib1 = ScriptLibrary(await running('a'));
    await lib1.store.writeJson('script/x', {'id': 'x', 'title': 'T'});
    await lib1.saveRecording('x', 3, Uint8List.fromList([9, 9, 9]));
    await lib1.savePrefs(
      'x',
      const RehearsalPrefs(
        speed: 1.5,
        notes: {
          2: [LineNote(about: 'a', text: 'moje')],
        },
      ),
    );
    await lib1.store.writeBytes('pack/x', Uint8List.fromList([5]));
    await lib1.saveSettings(const AppSettings(cleanTarget: 7));

    // uninstall: app dir gone, sdcard stays
    final fresh = install('b');
    expect(await fresh.keys(''), isEmpty);
    // the fresh install already wrote defaults
    await fresh.writeJson('settings', const AppSettings().toJson());
    final report = await fresh.sync();
    expect(report.restored, greaterThan(4));

    final lib2 = ScriptLibrary(fresh);
    expect((await lib2.loadPrefs('x')).speed, 1.5);
    expect((await lib2.loadPrefs('x')).notes[2]!.single.text, 'moje');
    expect(await lib2.loadRecording('rec/x/3'), [9, 9, 9]);
    expect(await lib2.store.readBytes('pack/x'), [5]);
    expect((await lib2.loadSettings()).cleanTarget, 7);
  });

  test('a script the app already has is never overwritten', () async {
    final old = await running('a');
    await old.writeJson('script/x', {'v': 'old'});
    await old.writeJson('prefs/x', {'speed': 1.5});
    await old.writeJson('script/y', {'v': 'gone'});
    final fresh = install('b');
    await fresh.writeJson('script/x', {'v': 'new'});
    await fresh.sync();
    expect(await fresh.readJson('script/x'), {'v': 'new'});
    expect(await fresh.readJson('prefs/x'), isNull);
    expect(await fresh.readJson('script/y'), {'v': 'gone'});
    // and the mirror now holds the newer one
    expect(await FileStore(sdcard).readJson('script/x'), {'v': 'new'});
  });

  test('defaults of a fresh install do not replace a richer backup', () async {
    await (await running('a')).writeJson('settings', {'cleanTarget': 7});
    final fresh = install('b'); // no access yet: not synced
    await fresh.writeJson('settings', {'cleanTarget': 3});
    expect(await FileStore(sdcard).readJson('settings'), {'cleanTarget': 7});
    await fresh.sync(); // access granted later
    expect(await fresh.readJson('settings'), {'cleanTarget': 7});
  });

  test('existing data reaches a mirror that was off', () async {
    final s = MirrorStore(FileStore(Directory('${tmp.path}/a')), _Gone());
    await s.writeJson('script/x', {'v': 1});
    await s.writeBytes('rec/x/0', Uint8List.fromList([7]));
    final on = MirrorStore(s.primary, FileStore(sdcard));
    expect(await FileStore(sdcard).keys(''), isEmpty);
    final report = await on.sync();
    expect(report.pushed, 2);
    expect(await FileStore(sdcard).readBytes('rec/x/0'), [7]);
    expect((await on.sync()).pushed, 0);
  });

  test('a torn file in the mirror is skipped, then replaced', () async {
    final a = await running('a');
    await a.writeJson('script/x', {'v': 1});
    await a.writeJson('script/y', {'v': 2});
    File('${sdcard.path}/script%2Fy.json').writeAsStringSync('{"v":');
    final fresh = install('b');
    expect((await fresh.sync()).restored, 1);
    expect(await fresh.readJson('script/x'), {'v': 1});
  });

  test('secrets live only in the mirror, and come back', () async {
    final s = await running('a');
    String? token = 'rt-1';
    String? pass;
    final slots = [
      SecretSlot(
        name: 'firebase',
        read: () async => token,
        write: (v) async => token = v,
      ),
      SecretSlot(
        name: 'pass',
        read: () async => pass,
        write: (v) async => pass = v,
      ),
    ];
    pass = 'sekret';
    await mirrorSecrets(s.mirror, slots);
    expect(await s.keys(''), isEmpty);
    token = null;
    pass = null; // the keystore dies with the uninstall
    await install('b').sync();
    expect(await install('b').keys(''), isEmpty);
    await mirrorSecrets(install('b').mirror, slots);
    expect(token, 'rt-1');
    expect(pass, 'sekret');
    token = 'rt-2'; // refreshed later: the copy follows
    await mirrorSecrets(s.mirror, slots);
    token = null;
    await mirrorSecrets(s.mirror, slots);
    expect(token, 'rt-2');
  });

  test('gate: no access does nothing; enable asks, then restores', () async {
    final old = await running('a');
    await old.writeJson('script/x', {'v': 1});
    final access = _Access();
    final gate = BackupGate(store: install('b'), access: access);
    expect(await gate.sync(), 0);
    expect(gate.active.value, isFalse);
    expect(await gate.enable(), 1);
    expect(access.asked, 1);
    expect(gate.active.value, isTrue);
    expect(await gate.store.readJson('script/x'), {'v': 1});
  });
}
