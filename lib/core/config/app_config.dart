import 'package:flutter/foundation.dart';

/// API / app constants.
///
/// Override anytime with:
/// `flutter run --dart-define=API_BASE=http://x.x.x.x:3000`
abstract final class AppConfig {
  /// Remote / LAN API base (same role as meimei-client `VITE_SERVER_BASEURL_APP`).
  static const lanDevBase = 'http://159.75.180.213:3000';

  static const localhostBase = 'http://159.75.180.213:3000';

  /// Compile-time override; empty means use platform default below.
  static const _apiBaseDefine = String.fromEnvironment('API_BASE');

  /// Default → remote server; override with `--dart-define=API_BASE=...`.
  static String get apiBase {
    if (_apiBaseDefine.isNotEmpty) return _apiBaseDefine;
    if (kIsWeb) return localhostBase;
    return lanDevBase;
  }

  static const appVersion = '1.0.0';
  static const connectTimeout = Duration(seconds: 60);
  static const receiveTimeout = Duration(seconds: 60);
}
