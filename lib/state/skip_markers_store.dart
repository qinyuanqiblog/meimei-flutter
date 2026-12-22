import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'meimei_skip_markers';
const _max = 300;

class MovieSkipMarker {
  const MovieSkipMarker({
    this.introEnd,
    this.outroStart,
    this.autoSkipIntro = true,
    this.autoSkipOutro = true,
    required this.updatedAt,
  });

  final int? introEnd;
  final int? outroStart;
  final bool autoSkipIntro;
  final bool autoSkipOutro;
  final int updatedAt;

  Map<String, dynamic> toJson() => {
        'introEnd': introEnd,
        'outroStart': outroStart,
        'autoSkipIntro': autoSkipIntro,
        'autoSkipOutro': autoSkipOutro,
        'updatedAt': updatedAt,
      };

  factory MovieSkipMarker.fromJson(Map<String, dynamic> json) {
    final intro = (json['introEnd'] as num?)?.toInt();
    final outro = (json['outroStart'] as num?)?.toInt();
    return MovieSkipMarker(
      introEnd: intro != null && intro >= 5 ? intro : null,
      outroStart: outro != null && outro >= 30 ? outro : null,
      autoSkipIntro: json['autoSkipIntro'] != false,
      autoSkipOutro: json['autoSkipOutro'] != false,
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

class SkipMarkersStore extends ChangeNotifier {
  SkipMarkersStore(this._prefs) {
    final raw = _prefs.getString(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      _markers = {
        for (final e in map.entries)
          if (e.value is Map)
            e.key: MovieSkipMarker.fromJson(Map<String, dynamic>.from(e.value as Map)),
      };
    } catch (_) {
      _markers = {};
    }
  }

  final SharedPreferences _prefs;
  Map<String, MovieSkipMarker> _markers = {};

  MovieSkipMarker? of(String movieId) => _markers[movieId];

  Future<void> save(String movieId, MovieSkipMarker marker) async {
    _markers[movieId] = marker;
    if (_markers.length > _max) {
      final sorted = _markers.entries.toList()
        ..sort((a, b) => b.value.updatedAt.compareTo(a.value.updatedAt));
      _markers = {
        for (final e in sorted.take(_max)) e.key: e.value,
      };
    }
    await _prefs.setString(
      _key,
      jsonEncode(_markers.map((k, v) => MapEntry(k, v.toJson()))),
    );
    notifyListeners();
  }
}
