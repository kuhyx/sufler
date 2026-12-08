import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sufler/storage/backup_gate.dart';

// coverage:ignore-file
// Platform glue: the channel is answered by MainActivity.kt.

/// [BackupAccess] over MainActivity's channel (MANAGE_EXTERNAL_STORAGE).
class ChannelBackupAccess implements BackupAccess {
  /// Creates the access.
  new();

  static const _channel = MethodChannel('com.kuhy.sufler/backup');

  bool _left = false;
  Completer<void>? _back;
  AppLifecycleListener? _listener;

  @override
  Future<bool> granted() async {
    try {
      return await _channel.invokeMethod<bool>('granted') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> request() async {
    _left = false;
    _back = Completer<void>();
    _listener ??= AppLifecycleListener(
      onHide: () => _left = true,
      onResume: () {
        if (_left) _back?.complete();
      },
    );
    await _channel.invokeMethod<void>('request');
  }

  @override
  Future<void> returned() async {
    final back = _back;
    if (back == null) return;
    // Returning from the page, or the permission turning up granted.
    unawaited(
      Future.doWhile(() async {
        await Future<void>.delayed(const Duration(seconds: 1));
        if (back.isCompleted) return false;
        if (await granted()) {
          back.complete();
          return false;
        }
        return true;
      }),
    );
    await back.future;
  }
}
