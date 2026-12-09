// phone-slot: not-shared-storage (names the path in comments only)
import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show LoginMirrorResult;

/// Brings the shared sync login (`/sdcard/kuhy-sync/login.json`) back after a
/// reinstall, asking for all-files access once when it cannot be read.
///
/// [sync] is `syncLoginMirror`. When it says `unavailable` and [asked] says
/// the user was not asked yet, [markAsked] is recorded and [ask] opens the
/// access page; [sync] then runs again to restore with the access just
/// granted. Declined, nothing is retried until the next install.
Future<LoginMirrorResult> restoreSyncLogin({
  required Future<LoginMirrorResult> Function() sync,
  required Future<bool> Function() asked,
  required Future<void> Function() markAsked,
  required Future<void> Function() ask,
}) async {
  final first = await sync();
  if (first != LoginMirrorResult.unavailable || await asked()) return first;
  await markAsked();
  await ask();
  return await sync();
}

/// Moves the Firebase session an older build kept under its own key to the
/// key every synced app shares (the one the login file copies), so an app
/// that was already signed in stays signed in and gets mirrored.
///
/// Never overwrites a session already under [current]. Returns whether it
/// moved one.
Future<bool> adoptLegacyCredentials({
  required String legacyKey,
  required String current,
  required Future<String?> Function(String key) read,
  required Future<void> Function(String key, String value) write,
  required Future<void> Function(String key) delete,
}) async {
  final old = await read(legacyKey);
  if (old == null || old.isEmpty) return false;
  final held = await read(current);
  if (held == null || held.isEmpty) await write(current, old);
  await delete(legacyKey);
  return held == null || held.isEmpty;
}
