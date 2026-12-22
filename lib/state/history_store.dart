import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models/movie_models.dart';
import '../data/movie_api.dart';

const resumeMinSeconds = 30;
const resumeMaxRatio = 0.9;
const _storageKey = 'meimei_history';
const _maxItems = 50;

bool isEpisodeCompleted(
  double progress,
  double duration, {
  double? outroStart,
}) {
  if (progress <= 0) return false;
  if (duration > 0 && progress / duration >= resumeMaxRatio) return true;
  if (outroStart != null && outroStart > 0 && progress >= outroStart) {
    return true;
  }
  return false;
}

int getValidResumeSeconds(
  double progress,
  double duration, {
  double? outroStart,
}) {
  if (progress < resumeMinSeconds) return 0;
  if (isEpisodeCompleted(progress, duration, outroStart: outroStart)) return 0;
  return progress.floor();
}

/// Best-effort parse "第12集" / "EP12" style names from cloud watch list.
int? parseEpisodeIndexFromName(String? name) {
  if (name == null || name.isEmpty) return null;
  final match = RegExp(r'(?:第\s*)?(\d+)\s*集').firstMatch(name) ??
      RegExp(r'(?:EP|E|ep|e)\s*(\d+)').firstMatch(name) ??
      RegExp(r'^(\d+)$').firstMatch(name.trim());
  if (match == null) return null;
  final n = int.tryParse(match.group(1)!);
  if (n == null || n <= 0) return null;
  return n;
}

class HistoryItem {
  HistoryItem({
    required this.id,
    required this.title,
    required this.episodeName,
    required this.episodeIndex,
    required this.progress,
    required this.duration,
    required this.updatedAt,
    this.coverUrl,
    this.sourceId,
    this.completed = false,
  });

  final String id;
  final String title;
  final String episodeName;
  final int episodeIndex;
  final double progress;
  final double duration;
  final int updatedAt;
  final String? coverUrl;
  final String? sourceId;
  final bool completed;

  HistoryItem copyWith({
    String? title,
    String? episodeName,
    int? episodeIndex,
    double? progress,
    double? duration,
    int? updatedAt,
    String? coverUrl,
    String? sourceId,
    bool? completed,
  }) {
    return HistoryItem(
      id: id,
      title: title ?? this.title,
      episodeName: episodeName ?? this.episodeName,
      episodeIndex: episodeIndex ?? this.episodeIndex,
      progress: progress ?? this.progress,
      duration: duration ?? this.duration,
      updatedAt: updatedAt ?? this.updatedAt,
      coverUrl: coverUrl ?? this.coverUrl,
      sourceId: sourceId ?? this.sourceId,
      completed: completed ?? this.completed,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'coverUrl': coverUrl,
        'episodeName': episodeName,
        'episodeIndex': episodeIndex,
        'sourceId': sourceId,
        'progress': progress,
        'duration': duration,
        'completed': completed,
        'updatedAt': updatedAt,
      };

  factory HistoryItem.fromJson(Map<String, dynamic> json) => HistoryItem(
        id: '${json['id']}',
        title: '${json['title'] ?? ''}',
        coverUrl: json['coverUrl'] as String?,
        episodeName: '${json['episodeName'] ?? '继续观看'}',
        episodeIndex: (json['episodeIndex'] as num?)?.toInt() ?? 0,
        sourceId: json['sourceId']?.toString(),
        progress: (json['progress'] as num?)?.toDouble() ?? 0,
        duration: (json['duration'] as num?)?.toDouble() ?? 0,
        completed: json['completed'] == true,
        updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
      );
}

class HistoryStore extends ChangeNotifier {
  HistoryStore(this._prefs, this._api) {
    _load();
  }

  final SharedPreferences _prefs;
  final MovieApi _api;
  List<HistoryItem> _items = [];

  List<HistoryItem> get items => List.unmodifiable(_items);

  List<HistoryItem> get continueWatching => _items
      .where(
        (h) =>
            !h.completed &&
            (h.progress >= resumeMinSeconds || h.episodeIndex > 0),
      )
      .take(8)
      .toList();

  void _load() {
    final raw = _prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List;
      _items = list
          .whereType<Map>()
          .map((e) => HistoryItem.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      _items = [];
    }
  }

  Future<void> _persist() async {
    await _prefs.setString(
      _storageKey,
      jsonEncode(_items.map((e) => e.toJson()).toList()),
    );
  }

  HistoryItem? find(String id) {
    for (final item in _items) {
      if (item.id == id) return item;
    }
    return null;
  }

  Future<void> upsert(HistoryItem item) async {
    _items = [
      item,
      ..._items.where((e) => e.id != item.id),
    ].take(_maxItems).toList();
    await _persist();
    notifyListeners();
  }

  Future<void> remove(String movieId) async {
    _items = _items.where((e) => e.id != movieId).toList();
    await _persist();
    notifyListeners();
    await _api.removeWatch(movieId);
  }

  Future<void> clear() async {
    _items = [];
    await _persist();
    notifyListeners();
    await _api.clearWatchList();
  }

  Future<void> syncFromCloud() async {
    final remote = await _api.getWatchList(limit: 50);
    if (remote.list.isEmpty) return;

    final map = <String, HistoryItem>{
      for (final item in _items) item.id: item,
    };

    for (final item in remote.list) {
      final existing = map[item.id];
      final remoteProgress = item.progressSeconds.toDouble();
      final remoteDuration =
          item.durationMinutes != null ? item.durationMinutes! * 60.0 : 0.0;

      final localEp = existing?.episodeIndex ?? 0;
      final parsedEp = parseEpisodeIndexFromName(item.episodeName);
      final localNewer =
          existing != null && existing.updatedAt >= item.updatedAt;
      final sameEpisode = existing != null &&
          (parsedEp == null || localEp <= 0 || parsedEp == localEp);

      final episodeIndex = () {
        if (localNewer && localEp > 0) return localEp;
        if (parsedEp != null && parsedEp > 0) return parsedEp;
        return localEp > 0 ? localEp : 1;
      }();

      final localProgress = existing?.progress ?? 0.0;
      // Never wipe local progress with a remote 0, and never copy an older
      // episode's remote progress onto a newer local episode.
      final progress = () {
        if (localNewer) {
          if (sameEpisode && remoteProgress > localProgress) {
            return remoteProgress;
          }
          return localProgress;
        }
        if (remoteProgress > 0) return remoteProgress;
        return sameEpisode ? localProgress : 0.0;
      }();

      final duration = () {
        final localDur = existing?.duration ?? 0.0;
        if (sameEpisode && localDur > 0 && (remoteDuration <= 0 || localNewer)) {
          return localDur;
        }
        if (remoteDuration > 0) return remoteDuration;
        return sameEpisode ? localDur : 0.0;
      }();

      final completed = (sameEpisode && existing.completed) ||
          isEpisodeCompleted(progress, duration);

      map[item.id] = HistoryItem(
        id: item.id,
        title: item.title.isNotEmpty ? item.title : (existing?.title ?? ''),
        coverUrl: item.coverUrl ?? existing?.coverUrl,
        episodeName: localNewer && existing.episodeName.isNotEmpty
            ? existing.episodeName
            : (item.episodeName ?? existing?.episodeName ?? '第$episodeIndex集'),
        episodeIndex: episodeIndex,
        sourceId: existing?.sourceId,
        progress: progress,
        duration: duration,
        completed: completed,
        updatedAt: mathMax(existing?.updatedAt ?? 0, item.updatedAt),
      );
    }

    _items = map.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _items = _items.take(_maxItems).toList();
    await _persist();
    notifyListeners();
  }

  Future<void> reportOpen({
    required Movie movie,
    required int episodeIndex,
    String? sourceId,
    String? episodeName,
  }) async {
    final existing = find(movie.id);
    // Never carry another episode's progress onto the newly opened episode.
    final sameEpisode =
        existing != null && existing.episodeIndex == episodeIndex;
    await upsert(
      HistoryItem(
        id: movie.id,
        title: movie.title,
        coverUrl: movie.coverUrl,
        episodeName: episodeName ?? '第$episodeIndex集',
        episodeIndex: episodeIndex,
        sourceId: sourceId,
        progress: sameEpisode ? existing.progress : 0,
        duration: sameEpisode
            ? existing.duration
            : (movie.durationMinutes != null
                ? movie.durationMinutes! * 60.0
                : 0),
        completed: sameEpisode ? existing.completed : false,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    await _api.reportWatch(
      movieId: movie.id,
      progressSeconds: sameEpisode ? existing.progress.floor() : 0,
      playSourceId: sourceId,
      playEpisodeId: '$episodeIndex',
      event: 'open',
    );
  }

  Future<void> saveProgress({
    required String movieId,
    required String title,
    String? coverUrl,
    required int episodeIndex,
    String? sourceId,
    String? episodeName,
    required double progress,
    required double duration,
    double? outroStart,
    bool reportRemote = true,
  }) async {
    // Never clobber a good local resume point with a zero / tiny write from
    // a load-in-flight dispose race.
    final existing = find(movieId);
    if (progress < 1 &&
        existing != null &&
        existing.episodeIndex == episodeIndex &&
        existing.progress >= resumeMinSeconds) {
      return;
    }

    final completed =
        isEpisodeCompleted(progress, duration, outroStart: outroStart);
    await upsert(
      HistoryItem(
        id: movieId,
        title: title,
        coverUrl: coverUrl,
        episodeName: episodeName ?? '第$episodeIndex集',
        episodeIndex: episodeIndex,
        sourceId: sourceId,
        progress: progress,
        duration: duration,
        completed: completed,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    if (!reportRemote) return;
    await _api.reportWatch(
      movieId: movieId,
      progressSeconds: progress.floor(),
      playSourceId: sourceId,
      playEpisodeId: '$episodeIndex',
      event: completed ? 'complete' : 'progress',
      completed: completed,
    );
  }
}

int mathMax(int a, int b) => a >= b ? a : b;
