import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _hwAccelKey = 'meimei_hw_accel';
const _decoderKey = 'meimei_hw_decoder';
const _rendererKey = 'meimei_android_renderer';
const _lowMemKey = 'meimei_low_memory';

/// Default demuxer buffer (~64MB) — smoother weak-network playback.
const kPlayerBufferNormal = 64 * 1024 * 1024;

/// Low-memory demuxer cache (~15MB, similar to Kazumi).
const kPlayerBufferLow = 15 * 1024 * 1024;

/// Hardware decoder options for libmpv `hwdec`.
const kHardwareDecoders = <String, String>{
  'auto': '自动',
  'auto-safe': '自动（安全）',
  'mediacodec': 'MediaCodec（Android）',
  'mediacodec-copy': 'MediaCodec Copy',
  'no': '关闭（软解）',
};

/// Android video output (`vo`) options.
const kAndroidRenderers = <String, String>{
  'auto': '自动',
  'gpu': 'GPU',
  'gpu-next': 'GPU Next',
  'mediacodec_embed': 'MediaCodec Embed',
};

/// Global player prefs (hardware acceleration, decoder, renderer, buffer).
class PlayerSettingsStore extends ChangeNotifier {
  PlayerSettingsStore(this._prefs) {
    _hardwareAcceleration = _prefs.getBool(_hwAccelKey) ?? true;
    _hardwareDecoder = _prefs.getString(_decoderKey) ?? 'auto';
    if (!kHardwareDecoders.containsKey(_hardwareDecoder)) {
      _hardwareDecoder = 'auto';
    }
    _androidRenderer = _prefs.getString(_rendererKey) ?? 'auto';
    if (!kAndroidRenderers.containsKey(_androidRenderer)) {
      _androidRenderer = 'auto';
    }
    _lowMemoryMode = _prefs.getBool(_lowMemKey) ?? false;
  }

  final SharedPreferences _prefs;
  late bool _hardwareAcceleration;
  late String _hardwareDecoder;
  late String _androidRenderer;
  late bool _lowMemoryMode;

  bool get hardwareAcceleration => _hardwareAcceleration;
  String get hardwareDecoder => _hardwareDecoder;
  String get androidRenderer => _androidRenderer;
  bool get lowMemoryMode => _lowMemoryMode;

  int get bufferSize =>
      _lowMemoryMode ? kPlayerBufferLow : kPlayerBufferNormal;

  /// Effective `hwdec` passed to media_kit.
  String get effectiveHwdec {
    if (!_hardwareAcceleration) return 'no';
    if (_hardwareDecoder == 'no') return 'no';
    return _hardwareDecoder;
  }

  /// Android `vo`; null means leave media_kit default / auto pick.
  String? get effectiveAndroidVo {
    if (_androidRenderer == 'auto') {
      // mediacodec_embed path forces matching decoder when that option is chosen.
      return null;
    }
    return _androidRenderer;
  }

  Future<void> setHardwareAcceleration(bool value) async {
    if (_hardwareAcceleration == value) return;
    _hardwareAcceleration = value;
    await _prefs.setBool(_hwAccelKey, value);
    notifyListeners();
  }

  Future<void> setHardwareDecoder(String value) async {
    if (!kHardwareDecoders.containsKey(value)) return;
    if (_hardwareDecoder == value) return;
    _hardwareDecoder = value;
    if (value != 'no' && !_hardwareAcceleration) {
      _hardwareAcceleration = true;
      await _prefs.setBool(_hwAccelKey, true);
    }
    if (value == 'no') {
      _hardwareAcceleration = false;
      await _prefs.setBool(_hwAccelKey, false);
    }
    await _prefs.setString(_decoderKey, value);
    notifyListeners();
  }

  Future<void> setAndroidRenderer(String value) async {
    if (!kAndroidRenderers.containsKey(value)) return;
    if (_androidRenderer == value) return;
    _androidRenderer = value;
    await _prefs.setString(_rendererKey, value);
    notifyListeners();
  }

  Future<void> setLowMemoryMode(bool value) async {
    if (_lowMemoryMode == value) return;
    _lowMemoryMode = value;
    await _prefs.setBool(_lowMemKey, value);
    notifyListeners();
  }
}
