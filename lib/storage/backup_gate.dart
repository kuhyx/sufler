import 'package:flutter/foundation.dart';
import 'package:sufler/storage/mirror_store.dart';
import 'package:sufler/storage/secret_mirror.dart';

/// The platform's "all files" access, which the backup copy needs (an
/// uninstall removes it, so a reinstall asks again).
abstract interface class BackupAccess {
  /// Whether the app may write to shared storage now.
  Future<bool> granted();

  /// Opens the system page where it is granted; returns as soon as it is
  /// open (the answer comes with [granted] after the app is back).
  Future<void> request();

  /// Completes when the app is back in front after the system page.
  Future<void> returned();
}

/// Ties the backup copy to the access it needs: [sync] when access is there,
/// [enable] to ask for it.
class BackupGate {
  /// Gate over [store] and its [access]; [secrets] are the keystore slots
  /// kept in step with the copy.
  new({
    required this.store,
    required this.access,
    this.secrets = const [],
    ValueNotifier<bool>? active,
  }) : active = active ?? ValueNotifier(false);

  /// The mirrored store.
  final MirrorStore store;

  /// Storage access.
  final BackupAccess access;

  /// Keystore slots mirrored next to the data.
  final List<SecretSlot> secrets;

  /// Whether the copy is being kept (access held at the last [sync]).
  final ValueNotifier<bool> active;

  /// Restores what a reinstall lost and refreshes the copy. Zero when there
  /// is no access or nothing was missing; never throws.
  Future<int> sync() async {
    try {
      if (!await access.granted()) {
        active.value = false;
        return 0;
      }
      // Secrets first: a restored keystore lets the relay work at once.
      await mirrorSecrets(store.mirror, secrets);
      final report = await store.sync();
      active.value = report.available;
      return report.restored;
    } on Object catch (e) {
      debugPrint('backup sync failed: $e');
      active.value = false;
      return 0;
    }
  }

  /// Asks for access (unless held), waits for the user to come back, then
  /// [sync]s. Returns how many records were restored.
  Future<int> enable() async {
    try {
      if (!await access.granted()) {
        await access.request();
        await access.returned();
      }
    } on Object catch (e) {
      debugPrint('backup access request failed: $e');
    }
    return await sync();
  }
}
