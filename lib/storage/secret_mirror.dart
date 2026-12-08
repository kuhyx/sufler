import 'package:flutter/foundation.dart';
import 'package:sufler/storage/mirror_store.dart';
import 'package:sufler/storage/store.dart';

/// One secret kept in the Android keystore (which an uninstall wipes).
@immutable
class SecretSlot {
  /// Names the slot [name]; [read] and [write] reach the keystore.
  const new({required this.name, required this.read, required this.write});

  /// Stable name in the mirror file.
  final String name;

  /// The keystore value, null when none.
  final Future<String?> Function() read;

  /// Stores [value] in the keystore.
  final Future<void> Function(String value) write;
}

const String _file = '${secretPrefix}keystore';

/// Keeps [slots] in step with a plaintext copy in [mirror] (shared
/// storage): a keystore value is copied out; a slot the keystore lost (a
/// reinstall) is filled back from the copy. Never throws.
///
/// Deliberate trade-off (same as the workout app's sync token): the Firebase
/// refresh token and the relay passphrase are readable by any app holding
/// all-files access, in return for the phone working again after a reinstall
/// with nothing re-entered.
Future<void> mirrorSecrets(Store mirror, List<SecretSlot> slots) async {
  try {
    final kept = <String, Object?>{...?await mirror.readJson(_file)};
    var changed = false;
    for (final slot in slots) {
      final live = await slot.read();
      final copy = kept[slot.name];
      if (live != null && live.isNotEmpty) {
        if (live != copy) {
          kept[slot.name] = live;
          changed = true;
        }
      } else if (copy is String && copy.isNotEmpty) {
        await slot.write(copy);
      }
    }
    if (changed) await mirror.writeJson(_file, kept);
  } on Object catch (e) {
    debugPrint('secret mirror failed: $e');
  }
}
