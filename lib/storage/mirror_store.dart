// phone-slot: not-shared-storage (names the path in comments only)
import 'package:flutter/foundation.dart';
import 'package:sufler/model/json.dart';
import 'package:sufler/storage/store.dart';

/// Keys under this prefix are credentials: they live only in the mirror
/// (see `secret_mirror.dart`), never in the app's own store.
const String secretPrefix = 'secret/';

/// What one [MirrorStore.sync] did.
@immutable
class MirrorSync {
  /// Creates the report.
  const new({this.restored = 0, this.pushed = 0, this.available = true});

  /// Records copied from the mirror into the app's own store.
  final int restored;

  /// Records copied (or refreshed) in the mirror.
  final int pushed;

  /// False when the mirror could not be read or written at all (no storage
  /// access): nothing was done.
  final bool available;
}

/// A [Store] that keeps a second copy of everything in [mirror], a place
/// that survives an uninstall (`/sdcard/Sufler`).
///
/// Every write and delete goes to [primary] first and then to [mirror]; a
/// failing mirror never fails the app (it is logged, and [sync] catches the
/// mirror up later). Reads only use [primary]. The mirror is written only
/// once a [sync] has reached it: before that the app may hold nothing but
/// defaults of a fresh install, which must not replace a richer backup.
///
/// [sync] runs at start and when the app returns from granting storage
/// access: it brings back what a reinstall lost, then copies what the mirror
/// lacks. Restoring only ever adds: a script (with all its prefs, pack,
/// recordings, notes) the app does not have is restored whole; a script it
/// has is never touched, so a poor fresh copy never replaces a richer
/// backup and a richer backup never replaces newer work.
class MirrorStore implements Store {
  /// Mirrors [primary] into [mirror].
  new(this.primary, this.mirror);

  /// The app's own store (app documents).
  final Store primary;

  /// The copy that survives an uninstall.
  final Store mirror;

  @override
  Future<Json?> readJson(String key) => primary.readJson(key);

  @override
  Future<Uint8List?> readBytes(String key) => primary.readBytes(key);

  @override
  Future<List<String>> keys(String prefix) => primary.keys(prefix);

  @override
  Future<void> writeJson(String key, Json value) async {
    await primary.writeJson(key, value);
    await _mirrored('write $key', () => mirror.writeJson(key, value));
  }

  @override
  Future<void> writeBytes(String key, Uint8List bytes) async {
    await primary.writeBytes(key, bytes);
    await _mirrored('write $key', () => mirror.writeBytes(key, bytes));
  }

  @override
  Future<void> delete(String key) async {
    await primary.delete(key);
    await _mirrored('delete $key', () => mirror.delete(key));
  }

  bool _armed = false;

  Future<void> _mirrored(String what, Future<void> Function() act) async {
    if (!_armed) return;
    try {
      await act();
    } on Object catch (e) {
      debugPrint('backup mirror $what failed: $e');
    }
  }

  /// Restores what the app lacks from the mirror, then updates the mirror.
  Future<MirrorSync> sync() async {
    final List<String> mirrored;
    try {
      mirrored = [
        for (final k in await mirror.keys(''))
          if (!k.startsWith(secretPrefix)) k,
      ];
    } on Object catch (e) {
      debugPrint('backup mirror unreadable: $e');
      return const MirrorSync(available: false);
    }
    try {
      final restored = await _restore(mirrored);
      final pushed = await _push();
      _armed = true;
      return MirrorSync(restored: restored, pushed: pushed);
    } on Object catch (e) {
      debugPrint('backup sync failed: $e');
      _armed = false;
      return const MirrorSync(available: false);
    }
  }

  Future<int> _restore(List<String> mirrored) async {
    final own = await primary.keys('');
    final ownScripts = {
      for (final k in own)
        if (k.startsWith('script/')) k.substring('script/'.length),
    };
    var count = 0;
    for (final key in mirrored) {
      final id = scriptIdOf(key);
      final take = id != null
          ? !ownScripts.contains(id)
          // App-wide records (settings, device id): the mirror's win only
          // while the app holds no script, i.e. on a fresh install.
          : ownScripts.isEmpty || !own.contains(key);
      if (take && await _copy(mirror, primary, key)) count++;
    }
    return count;
  }

  Future<int> _push() async {
    var count = 0;
    for (final key in await primary.keys('')) {
      if (key.startsWith(secretPrefix)) continue;
      final json = await primary.readJson(key);
      if (json != null) {
        final kept = await _tryRead(() => mirror.readJson(key));
        if (kept != null && _sameJson(kept, json)) continue;
        await mirror.writeJson(key, json);
        count++;
        continue;
      }
      final bytes = await primary.readBytes(key);
      if (bytes == null) continue;
      final kept = await _tryRead(() => mirror.readBytes(key));
      if (kept != null && listEquals(kept, bytes)) continue;
      await mirror.writeBytes(key, bytes);
      count++;
    }
    return count;
  }

  static bool _sameJson(Json a, Json b) => mapEquals(a, b) || '$a' == '$b';

  /// A record the mirror cannot parse is as good as missing: rewritten.
  static Future<T?> _tryRead<T>(Future<T?> Function() read) async {
    try {
      return await read();
    } on Object {
      return null;
    }
  }

  /// Copies [key] from [from] to [to]; false when [from] has nothing
  /// readable under it (a torn file), which is skipped, never fatal.
  static Future<bool> _copy(Store from, Store to, String key) async {
    final json = await _tryRead(() => from.readJson(key));
    if (json != null) {
      await to.writeJson(key, json);
      return true;
    }
    final bytes = await _tryRead(() => from.readBytes(key));
    if (bytes == null) return false;
    await to.writeBytes(key, bytes);
    return true;
  }
}

/// The script a store key belongs to (`rec/<id>/3` -> `<id>`), or null for
/// app-wide keys (`settings`, `device/id`).
String? scriptIdOf(String key) {
  const scoped = [
    'script/',
    'prefs/',
    'pack/',
    'rec/',
    'backup/',
    'source/',
    'meta/',
    'edits/',
    'asks/',
    'sent/',
  ];
  for (final prefix in scoped) {
    if (!key.startsWith(prefix)) continue;
    final rest = key.substring(prefix.length);
    final slash = rest.indexOf('/');
    return slash < 0 ? rest : rest.substring(0, slash);
  }
  return null;
}
