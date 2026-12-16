import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:modori/core/generated/api.dart';
import 'package:modori/core/runtime.dart';

/// The OS must accept the batch before the engine checkpoints its cursor.
class AlertSocket {
  AlertSocket({required this.mac, required this.onBatch});
  final bool mac;
  final void Function() onBatch;
  static const channel = MethodChannel('modori/alerts');
  Hub? _hub;

  void close() {
    _hub?.close();
    _hub = null;
  }

  void connect(String base) {
    close();
    if (base.isEmpty) return;
    final hub = _hub = coreStore.connect(base: base, mac: mac);
    unawaited(_listen(hub));
  }

  Future<void> _listen(Hub hub) async {
    final feed = await hub.subscribe(alerts: true);
    try {
      while (_hub == hub) {
        final raw = await feed.nextEvent();
        if (raw == null || _hub != hub) break;
        onBatch();
        var delivered = false;
        try {
          if (mac) await channel.invokeMethod<void>('batch', jsonDecode(raw));
          delivered = true;
        } on MissingPluginException {
          return;
        } on PlatformException {
          // Rust will reconnect from the last confirmed batch.
        } finally {
          if (_hub == hub) await feed.confirm(success: delivered);
        }
      }
    } finally {
      feed.stop();
    }
  }
}
