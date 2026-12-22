import 'package:dio/dio.dart';

import 'package:meimei_application/data/models/movie_models.dart';

/// Pure Dio smoke (no Flutter plugins). Run: `dart run tool/smoke_movie_api.dart`
Future<void> main() async {
  final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000'));
  dio.options.headers['X-Device-Id'] = 'smoke_device';

  dynamic unwrap(Response res) {
    final body = res.data;
    if (body is Map && body['success'] == true) return body['data'];
    throw StateError('bad envelope: ${res.statusCode} $body');
  }

  final homeRaw = await unwrap(await dio.get('/movie/home'));
  final home =
      HomeRecommendResponse.fromJson(Map<String, dynamic>.from(homeRaw as Map));
  print('home banners=${home.banners.length} hot=${home.hot.length}');
  if (home.banners.isEmpty) throw StateError('empty banners');

  final id = home.banners.first.id;
  final detailRaw = await unwrap(await dio.get('/movie/$id'));
  final detail = Movie.fromJson(Map<String, dynamic>.from(detailRaw as Map));
  print('detail ${detail.title}');

  final sourcesRaw = await unwrap(await dio.get('/movie/$id/sources'));
  final sources = (sourcesRaw as List).length;
  print('sources $sources');

  final rankRaw = await unwrap(
    await dio.get('/movie/ranking', queryParameters: {
      'page': 1,
      'size': 10,
      'type': 'film',
      'rank': 'hot',
    }),
  );
  final ranking =
      MovieListResponse.fromJson(Map<String, dynamic>.from(rankRaw as Map));
  print('ranking ${ranking.list.length}');
  print('SMOKE_OK');
}
