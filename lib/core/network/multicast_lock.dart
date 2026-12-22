import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android Wi‑Fi multicast lock for SSDP / DLNA discovery.
///
/// Pure-Dart `dlna_dart` cannot acquire [WifiManager.MulticastLock]; without
/// it many OEM ROMs drop multicast and device search stays empty.
abstract final class MulticastLock {
  static const _channel = MethodChannel('meimei/multicast');

  static Future<void> acquire() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<bool>('acquire');
    } catch (_) {}
  }

  /// Opens system screen-cast / Miracast settings. Returns false if unavailable.
  static Future<bool> openSystemCastSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('openCastSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> release() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<bool>('release');
    } catch (_) {}
  }
}
