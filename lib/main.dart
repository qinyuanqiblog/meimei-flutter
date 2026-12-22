import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/device/device_id.dart';
import 'core/network/api_client.dart';
import 'data/movie_api.dart';
import 'router/app_router.dart';
import 'state/favorite_seen_store.dart';
import 'state/history_store.dart';
import 'state/player_settings_store.dart';
import 'state/search_history_store.dart';
import 'state/skip_markers_store.dart';
import 'state/theme_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  final prefs = await SharedPreferences.getInstance();
  final deviceId = DeviceId(prefs);
  final apiClient = ApiClient(deviceId: deviceId);
  final movieApi = MovieApi(apiClient);
  final historyStore = HistoryStore(prefs, movieApi);
  final searchHistoryStore = SearchHistoryStore(prefs);
  final favoriteSeenStore = FavoriteSeenStore(prefs);
  final skipMarkersStore = SkipMarkersStore(prefs);
  final themeStore = ThemeStore(prefs);
  final playerSettingsStore = PlayerSettingsStore(prefs);
  final router = createAppRouter();

  runApp(
    MeimeiRoot(
      router: router,
      movieApi: movieApi,
      historyStore: historyStore,
      searchHistoryStore: searchHistoryStore,
      favoriteSeenStore: favoriteSeenStore,
      skipMarkersStore: skipMarkersStore,
      themeStore: themeStore,
      playerSettingsStore: playerSettingsStore,
    ),
  );
}