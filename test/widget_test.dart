import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:meimei_application/app.dart';
import 'package:meimei_application/core/device/device_id.dart';
import 'package:meimei_application/core/network/api_client.dart';
import 'package:meimei_application/data/movie_api.dart';
import 'package:meimei_application/router/app_router.dart';
import 'package:meimei_application/state/favorite_seen_store.dart';
import 'package:meimei_application/state/history_store.dart';
import 'package:meimei_application/state/player_settings_store.dart';
import 'package:meimei_application/state/search_history_store.dart';
import 'package:meimei_application/state/skip_markers_store.dart';
import 'package:meimei_application/state/theme_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('home shell loads mocked recommend', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final deviceId = DeviceId(prefs);
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost:3000'));
    final adapter = DioAdapter(dio: dio);
    dio.httpClientAdapter = adapter;

    adapter.onGet(
      '/movie/home',
      (server) => server.reply(200, {
        'success': true,
        'data': {
          'banners': [
            {
              'id': '1',
              'title': '测试影片',
              'isEnd': false,
              'categories': [],
              'director': [],
              'actors': [],
            }
          ],
          'hot': [],
          'recommend': [],
          'anime': [],
        },
      }),
    );
    adapter.onGet(
      '/column/list',
      (server) => server.reply(200, {
        'success': true,
        'data': {'total': 0, 'list': [], 'kinds': []},
      }),
      queryParameters: {'page': 1, 'size': 8},
    );
    adapter.onGet(
      '/watch/list',
      (server) => server.reply(200, {
        'success': true,
        'data': {'total': 0, 'list': []},
      }),
      queryParameters: {'page': 1, 'limit': 50},
    );

    final apiClient = ApiClient(deviceId: deviceId, dio: dio);
    final movieApi = MovieApi(apiClient);
    final router = createAppRouter();

    await tester.pumpWidget(
      MeimeiRoot(
        router: router,
        movieApi: movieApi,
        historyStore: HistoryStore(prefs, movieApi),
        searchHistoryStore: SearchHistoryStore(prefs),
        favoriteSeenStore: FavoriteSeenStore(prefs),
        skipMarkersStore: SkipMarkersStore(prefs),
        themeStore: ThemeStore(prefs),
        playerSettingsStore: PlayerSettingsStore(prefs),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('梅梅'), findsOneWidget);
    expect(find.text('首页'), findsWidgets);
    expect(find.text('测试影片'), findsOneWidget);
  });
}
