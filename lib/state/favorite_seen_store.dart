import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'meimei_favorite_seen';
const _max = 500;

/// Tracks last-seen latestEpisode per movie for “有更新” badge.
class FavoriteSeenStore extends ChangeNotifier {
  FavoriteSeenStore(this._prefs) {
    final raw = _prefs.getString(_key);
    if (raw != null && raw.isNotEmpty) {
      try {
        final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        _seen = {
          for (final e in map.entries) e.key: (e.value as num?)?.toInt() ?? 0,
        };
      } catch (_) {
        _seen = {};
      }
    }
  }

  final SharedPreferences _prefs;
  Map<String, int> _seen = {};

  bool hasUpdate(String movieId, int? latestEpisode) {
    if (latestEpisode == null || latestEpisode <= 0) return false;
    final prev = _seen[movieId];
    if (prev == null) return false;
    return latestEpisode > prev;
  }

  Future<void> markSeen(String movieId, int? latestEpisode) async {
    if (latestEpisode == null) return;
    _seen[movieId] = latestEpisode;
    if (_seen.length > _max) {
      final keys = _seen.keys.take(_seen.length - _max).toList();
      for (final k in keys) {
        _seen.remove(k);
      }
    }
    await _prefs.setString(_key, jsonEncode(_seen));
    notifyListeners();
  }
}
