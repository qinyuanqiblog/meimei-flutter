import '../core/network/api_client.dart';
import 'models/movie_models.dart';

class MovieApi {
  MovieApi(this._client);

  final ApiClient _client;

  Future<HomeRecommendResponse> getHomeRecommend() {
    return _client.get(
      '/movie/home',
      parse: (data) =>
          HomeRecommendResponse.fromJson(Map<String, dynamic>.from(data as Map)),
    );
  }

  Future<MovieListResponse> getMovieList({
    int page = 1,
    int size = 24,
    String? category,
    String? type,
    String? area,
    String? year,
    String? keyword,
    String? sortBy,
  }) {
    return _client.get(
      '/movie/list',
      query: {
        'page': page,
        'size': size,
        if (category != null && category.isNotEmpty) 'category': category,
        if (type != null && type.isNotEmpty) 'type': type,
        if (area != null && area.isNotEmpty) 'area': area,
        if (year != null && year.isNotEmpty) 'year': year,
        if (keyword != null && keyword.isNotEmpty) 'keyword': keyword,
        if (sortBy != null && sortBy.isNotEmpty) 'sortBy': sortBy,
      },
      parse: (data) =>
          MovieListResponse.fromJson(Map<String, dynamic>.from(data as Map)),
    );
  }

  Future<Movie> getMovieDetail(String id) {
    return _client.get(
      '/movie/$id',
      parse: (data) => Movie.fromJson(Map<String, dynamic>.from(data as Map)),
    );
  }

  Future<MovieListResponse> getRanking({
    int page = 1,
    int size = 20,
    String type = 'film',
    String rank = 'hot',
  }) async {
    final res = await _client.getOrNull(
      '/movie/ranking',
      query: {'page': page, 'size': size, 'type': type, 'rank': rank},
      parse: (data) =>
          MovieListResponse.fromJson(Map<String, dynamic>.from(data as Map)),
    );
    return res ?? const MovieListResponse(total: 0, list: []);
  }

  Future<ColumnListResponse> getColumnList({
    String? kind,
    int page = 1,
    int size = 20,
  }) async {
    final res = await _client.getOrNull(
      '/column/list',
      query: {
        'page': page,
        'size': size,
        if (kind != null && kind.isNotEmpty) 'kind': kind,
      },
      parse: (data) =>
          ColumnListResponse.fromJson(Map<String, dynamic>.from(data as Map)),
    );
    return res ?? const ColumnListResponse(total: 0, list: []);
  }

  Future<ColumnDetail?> getColumnDetail(
    String id, {
    int page = 1,
    int size = 24,
  }) {
    return _client.getOrNull(
      '/column/$id',
      query: {'page': page, 'size': size},
      parse: (data) =>
          ColumnDetail.fromJson(Map<String, dynamic>.from(data as Map)),
    );
  }

  Future<List<Movie>> getRelatedMovies(String id, {int size = 6}) async {
    final res = await _client.getOrNull(
      '/movie/$id/related',
      query: {'size': size},
      parse: (data) => (data as List)
          .whereType<Map>()
          .map((e) => Movie.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
    return res ?? const [];
  }

  Future<List<PlaySource>> getMovieSources(String id) {
    return _client.get(
      '/movie/$id/sources',
      parse: (data) => (data as List)
          .whereType<Map>()
          .map((e) => PlaySource.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  Future<PlayResult> getPlayUrl(
    String id, {
    required String sourceId,
    int? episode,
  }) {
    return _client.get(
      '/movie/$id/play',
      query: {
        'sourceId': sourceId,
        if (episode != null) 'episode': episode,
      },
      parse: (data) =>
          PlayResult.fromJson(Map<String, dynamic>.from(data as Map)),
    );
  }

  Future<bool> getFavoriteStatus(String movieId) async {
    final res = await _client.getOrNull(
      '/favorite/status',
      query: {'movieId': movieId},
      parse: (data) =>
          Map<String, dynamic>.from(data as Map)['favorited'] == true,
    );
    return res ?? false;
  }

  Future<MovieListResponse> getFavoriteList({int page = 1, int limit = 50}) async {
    final res = await _client.getOrNull(
      '/favorite/list',
      query: {'page': page, 'limit': limit},
      parse: (data) =>
          MovieListResponse.fromJson(Map<String, dynamic>.from(data as Map)),
    );
    return res ?? const MovieListResponse(total: 0, list: []);
  }

  Future<void> addFavorite(String movieId) async {
    await _client.post(
      '/favorite/add',
      data: {'movieId': movieId},
      parse: (_) => null,
    );
  }

  Future<void> removeFavorite(String movieId) async {
    await _client.post(
      '/favorite/remove',
      data: {'movieId': movieId},
      parse: (_) => null,
    );
  }

  Future<void> reportWatch({
    required String movieId,
    int? progressSeconds,
    String? playSourceId,
    String? playEpisodeId,
    String? event,
    bool? completed,
  }) async {
    await _client.postOrNull(
      '/watch/report',
      data: {
        'movieId': movieId,
        if (progressSeconds != null) 'progressSeconds': progressSeconds,
        if (playSourceId != null) 'playSourceId': playSourceId,
        if (playEpisodeId != null) 'playEpisodeId': playEpisodeId,
        if (event != null) 'event': event,
        if (completed != null) 'completed': completed,
      },
      parse: (_) => null,
    );
  }

  Future<void> reportPlayEvent({
    required String movieId,
    required String event,
    String? playSourceId,
    int? siteId,
    int? fromSiteId,
    int? toSiteId,
    Map<String, dynamic>? meta,
  }) async {
    await _client.postOrNull(
      '/watch/event',
      data: {
        'movieId': movieId,
        'event': event,
        if (playSourceId != null) 'playSourceId': playSourceId,
        if (siteId != null) 'siteId': siteId,
        if (fromSiteId != null) 'fromSiteId': fromSiteId,
        if (toSiteId != null) 'toSiteId': toSiteId,
        if (meta != null) 'meta': meta,
      },
      parse: (_) => null,
    );
  }

  Future<({int total, List<WatchListItem> list})> getWatchList({
    int page = 1,
    int limit = 50,
  }) async {
    final res = await _client.getOrNull(
      '/watch/list',
      query: {'page': page, 'limit': limit},
      parse: (data) {
        final map = Map<String, dynamic>.from(data as Map);
        final list = (map['list'] as List?)
                ?.whereType<Map>()
                .map((e) => WatchListItem.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const <WatchListItem>[];
        return (
          total: (map['total'] as num?)?.toInt() ?? list.length,
          list: list,
        );
      },
    );
    return res ?? (total: 0, list: <WatchListItem>[]);
  }

  Future<void> removeWatch(String movieId) async {
    await _client.postOrNull(
      '/watch/remove',
      data: {'movieId': movieId},
      parse: (_) => null,
    );
  }

  Future<void> clearWatchList() async {
    await _client.postOrNull(
      '/watch/clear',
      data: <String, dynamic>{},
      parse: (_) => null,
    );
  }
}
