// coverage:ignore-file
// Platform glue: needs a real path_provider host; FileStore itself is tested.
import 'dart:io';

import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show kE2ePassphraseKey, kSecureStorage;
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sufler/storage/backup_access.dart';
import 'package:sufler/storage/backup_gate.dart';
import 'package:sufler/storage/file_store.dart';
import 'package:sufler/storage/mirror_store.dart';
import 'package:sufler/storage/secret_mirror.dart';
import 'package:sufler/storage/store.dart';

/// Where the copy that survives an uninstall lives.
const String backupDir = '/sdcard/Sufler';

/// Same key as `secureCredentialStore()` in assist/firebase_session.dart.
const String _firebaseCredentials = 'sufler.firebase.credentials';

const String _asked = 'backup-asked';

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
        read: () => secure.read(key: _firebaseCredentials),
        write: (v) => secure.write(key: _firebaseCredentials, value: v),
      ),
      SecretSlot(
        name: 'passphrase',
        read: () => kSecureStorage.read(key: kE2ePassphraseKey),
        write: (v) => kSecureStorage.write(key: kE2ePassphraseKey, value: v),
      ),
    ],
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
