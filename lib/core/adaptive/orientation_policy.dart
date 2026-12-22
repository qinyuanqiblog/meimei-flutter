import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'form_factor.dart';

/// Central place for orientation locks (player vs browse).
abstract final class OrientationPolicy {
  static const _channel = MethodChannel('meimei/orientation');

  /// Android: `Settings.System.ACCELEROMETER_ROTATION != 0`.
  /// Other platforms / errors → `true` (treat as free rotate).
  static Future<bool> isAutoRotateEnabled() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return true;
    }
    try {
      final enabled = await _channel.invokeMethod<bool>('isAutoRotateEnabled');
      return enabled ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Browsing: allow all; TV hosts usually stay landscape via system.
  static Future<void> allowAll() {
    return SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  /// Immersive player: lock landscape on phone/tablet; TV already landscape.
  static Future<void> lockLandscapeForPlayback(AppFormFactor formFactor) {
    if (formFactor == AppFormFactor.tv || formFactor == AppFormFactor.desktop) {
      return allowAll();
    }
    return SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  /// Fullscreen after settle: keep landscape preferred but allow portrait
  /// so rotate-back can exit fullscreen (sensor must be able to switch).
  static Future<void> playerFullscreenAllowPortraitExit(
    AppFormFactor formFactor,
  ) {
    if (formFactor == AppFormFactor.tv || formFactor == AppFormFactor.desktop) {
      return allowAll();
    }
    return SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
      DeviceOrientation.portraitUp,
    ]);
  }

  /// Optional: phone-only portrait for certain settings screens.
  static Future<void> lockPortraitPhone(AppFormFactor formFactor) {
    if (formFactor != AppFormFactor.phone) return allowAll();
    return SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
  }
}
