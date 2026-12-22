import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// 统计分端，与后端 `normalizeClient` / meimei-client `getClientPlatform` 对齐。
String getClientPlatform() {
  if (kIsWeb) return 'h5';
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
      return 'android';
    case TargetPlatform.iOS:
      return 'ios';
    default:
      return 'unknown';
  }
}
