// coverage:ignore-file
// Platform glue: only loads in a browser; IdbStore itself is tested.
import 'package:idb_shim/idb_browser.dart';
import 'package:sufler/storage/backup_gate.dart';
import 'package:sufler/storage/idb_store.dart';
import 'package:sufler/storage/store.dart';

/// IndexedDB in the browser profile; no uninstall to survive, no gate.
Future<(Store, BackupGate?)> openStorage() async =>
    (IdbStore(idbFactoryBrowser), null);

/// The store alone.
Future<Store> openStore() async => (await openStorage()).$1;
