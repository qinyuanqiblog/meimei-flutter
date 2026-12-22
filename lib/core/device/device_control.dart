import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Native system media volume and window/screen brightness bridge.
///
/// Android: `AudioManager.STREAM_MUSIC` + `Window.attributes.screenBrightness`.
/// iOS: `AVAudioSession.outputVolume` / hidden `MPVolumeView` + `UIScreen.main.brightness`.
/// Other platforms (web / desktop): unsupported — callers fall back to player volume / overlay.
abstract final class DeviceControl {
  static const _channel = MethodChannel('meimei/device_control');

  /// Whether native system media volume & screen brightness are supported.
  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Current system media volume in `[0.0, 1.0]`, or `null` if unavailable.
  static Future<double?> getVolume() async {
    if (!isSupported) return null;
    try {
      final v = await _channel.invokeMethod<double>('getVolume');
      return v?.clamp(0.0, 1.0);
    } catch (_) {
      return null;
    }
  }

  /// Set system media volume in `[0.0, 1.0]` without showing the system UI popup.
  static Future<void> setVolume(double value) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>(
        'setVolume',
        {'value': value.clamp(0.0, 1.0)},
      );
    } catch (_) {}
  }

  /// Current window/screen brightness in `[0.0, 1.0]`, or `null` if unavailable.
  static Future<double?> getBrightness() async {
    if (!isSupported) return null;
    try {
      final v = await _channel.invokeMethod<double>('getBrightness');
      return v?.clamp(0.0, 1.0);
    } catch (_) {
      return null;
    }
  }

  /// Set window/screen brightness in `[0.0, 1.0]`.
  static Future<void> setBrightness(double value) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>(
        'setBrightness',
        {'value': value.clamp(0.0, 1.0)},
      );
    } catch (_) {}
  }

  /// Restore brightness back to system / auto control when leaving the player.
  static Future<void> resetBrightness() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('resetBrightness');
    } catch (_) {}
  }
}
