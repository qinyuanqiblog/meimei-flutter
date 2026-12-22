import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/adaptive/adaptive_scope.dart';
import 'core/adaptive/breakpoints.dart';
import 'core/adaptive/form_factor.dart';
import 'core/theme/meimei_theme.dart';
import 'data/movie_api.dart';
import 'state/favorite_seen_store.dart';
import 'state/history_store.dart';
import 'state/player_settings_store.dart';
import 'state/search_history_store.dart';
import 'state/skip_markers_store.dart';
import 'state/theme_store.dart';

class MeimeiApp extends StatelessWidget {
  const MeimeiApp({
    super.key,
    required this.router,
    this.movieApi,
  });

  final GoRouter router;

  /// Optional override for tests.
  final MovieApi? movieApi;

  @override
  Widget build(BuildContext context) {
    final bootstrap = buildMeimeiTheme(
      const AdaptiveMetrics(
        formFactor: AppFormFactor.phone,
        sizeClass: WindowSizeClass.compact,
        orientation: Orientation.portrait,
        size: Size(390, 844),
        leanback: false,
      ),
    );

    Widget app = MaterialApp.router(
      title: '梅梅影院',
      debugShowCheckedModeBanner: false,
      theme: bootstrap,
      routerConfig: router,
      builder: (context, child) {
        return AdaptiveScope(
          child: Builder(
            builder: (context) {
              final metrics = AdaptiveScope.of(context);
              final palette = context.watch<ThemeStore>().palette;
              return Theme(
                data: buildMeimeiTheme(metrics, palette),
                child: child ?? const SizedBox.shrink(),
              );
            },
          ),
        );
      },
    );

    if (movieApi != null) {
      app = Provider<MovieApi>.value(value: movieApi!, child: app);
    }

    return app;
  }
}

/// Root providers wired in main / tests.
class MeimeiRoot extends StatelessWidget {
  const MeimeiRoot({
    super.key,
    required this.router,
    required this.movieApi,
    required this.historyStore,
    required this.searchHistoryStore,
    required this.favoriteSeenStore,
    required this.skipMarkersStore,
    required this.themeStore,
    required this.playerSettingsStore,
  });

  final GoRouter router;
  final MovieApi movieApi;
  final HistoryStore historyStore;
  final SearchHistoryStore searchHistoryStore;
  final FavoriteSeenStore favoriteSeenStore;
  final SkipMarkersStore skipMarkersStore;
  final ThemeStore themeStore;
  final PlayerSettingsStore playerSettingsStore;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<MovieApi>.value(value: movieApi),
        ChangeNotifierProvider<HistoryStore>.value(value: historyStore),
        ChangeNotifierProvider<SearchHistoryStore>.value(
          value: searchHistoryStore,
        ),
        ChangeNotifierProvider<FavoriteSeenStore>.value(
          value: favoriteSeenStore,
        ),
        ChangeNotifierProvider<SkipMarkersStore>.value(
          value: skipMarkersStore,
        ),
        ChangeNotifierProvider<ThemeStore>.value(value: themeStore),
        ChangeNotifierProvider<PlayerSettingsStore>.value(
          value: playerSettingsStore,
        ),
      ],
      child: MeimeiApp(router: router),
    );
  }
}
