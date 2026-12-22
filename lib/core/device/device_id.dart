import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

const _key = 'meimei_device_id';

class DeviceId {
  DeviceId(this._prefs);

  final SharedPreferences _prefs;
  String? _cached;

  String get value {
    if (_cached != null) return _cached!;
    final existing = _prefs.getString(_key);
    if (existing != null && existing.isNotEmpty) {
      _cached = existing;
      return existing;
    }
    final id =
        'dev_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}_${Random().nextInt(1 << 32).toRadixString(36)}';
    _prefs.setString(_key, id);
    _cached = id;
    return id;
  }
}
