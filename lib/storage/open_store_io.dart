// coverage:ignore-file
// Platform glue: needs a real path_provider host; FileStore itself is tested.
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart' show SecureCredentialStore;
import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show LoginMirror, kE2ePassphraseKey, kSecureStorage, syncLoginMirror;
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sufler/storage/backup_access.dart';
import 'package:sufler/storage/backup_gate.dart';
import 'package:sufler/storage/file_store.dart';
import 'package:sufler/storage/login_restore.dart';
import 'package:sufler/storage/mirror_store.dart';
import 'package:sufler/storage/secret_mirror.dart';
import 'package:sufler/storage/store.dart';

/// The slot suffix of a scratch build (`--dart-define SYNC_NAMESPACE=...`,
/// `sandbox/slot3`) as one folder-name part; empty in the real app, so a slot
/// never shares a shared-storage folder with it.
final String _namespace = const String.fromEnvironment('SYNC_NAMESPACE')
    .replaceAll('/', '-');

/// Where the copy that survives an uninstall lives.
final String backupDir = _namespace == ''
    ? '/sdcard/Sufler'
    : '/sdcard/Sufler-$_namespace';

/// Where the shared sync login lives (the apps' `/sdcard/kuhy-sync`).
final String loginDir = _namespace == ''
    ? '/sdcard/kuhy-sync'
    : '/sdcard/kuhy-sync-$_namespace';

/// What builds before the shared login file kept the session under.
const String _legacyCredentials = 'sufler.firebase.credentials';

const String _asked = 'backup-asked';
const String _askedLogin = 'login-mirror-asked';

/// JSON + byte files under the app documents directory, mirrored in
/// [backupDir]. Restores a reinstall's lost data before returning.
Future<(Store, BackupGate?)> openStorage() async {
  final docs = await getApplicationDocumentsDirectory();
  final store = MirrorStore(
    FileStore(Directory('${docs.path}/sufler')),
    FileStore(Directory(backupDir)),
  );
  const secure = FlutterSecureStorage();
  final gate = BackupGate(
    store: store,
    access: ChannelBackupAccess(),
    secrets: [
      SecretSlot(
        name: 'firebase',
        read: () => secure.read(key: SecureCredentialStore.defaultKey),
        write: (v) =>
            secure.write(key: SecureCredentialStore.defaultKey, value: v),
      ),
      SecretSlot(
        name: 'passphrase',
        read: () => kSecureStorage.read(key: kE2ePassphraseKey),
        write: (v) => kSecureStorage.write(key: kE2ePassphraseKey, value: v),
      ),
    ],
  );
  await adoptLegacyCredentials(
    legacyKey: _legacyCredentials,
    current: SecureCredentialStore.defaultKey,
    read: (k) => secure.read(key: k),
    write: (k, v) => secure.write(key: k, value: v),
    delete: (k) => secure.delete(key: k),
  );
  LoginMirror.directory = loginDir;
  // The sync login shared by the apps (/sdcard/kuhy-sync/login.json) first:
  // a restored keystore is what the relay and the secret copy read next.
  await restoreSyncLogin(
    sync: syncLoginMirror,
    asked: () async => await store.primary.readJson(_askedLogin) != null,
    markAsked: () => store.primary.writeJson(_askedLogin, {'asked': true}),
    ask: gate.enable,
  );
  await gate.sync();
  if (!gate.active.value &&
      (await store.primary.keys('script/')).isEmpty &&
      await store.primary.readJson(_asked) == null) {
    // A fresh install without access: ask once now, so the first launch can
    // already show the restored library (the page returns here). Declined,
    // the library's backup icon asks again.
    await store.primary.writeJson(_asked, {'asked': true});
    await gate.enable();
  }
  // Leaving the app is when an uninstall can follow: refresh the copy then
  // (also picks up a sign-in or passphrase entered meanwhile).
  AppLifecycleListener(onHide: gate.sync);
  return (store, gate);
}

/// The store alone.
Future<Store> openStore() async => (await openStorage()).$1;
