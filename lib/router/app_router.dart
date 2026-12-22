import 'package:go_router/go_router.dart';

import '../features/discover/discover_page.dart';
import '../features/favorites/favorites_page.dart';
import '../features/history/history_page.dart';
import '../features/live/live_tv_page.dart';
import '../features/movie/movie_detail_page.dart';
import '../features/player/player_settings_page.dart';
import '../features/search/search_page.dart';
import '../features/shell/adaptive_shell.dart';
import '../features/topic/topic_detail_page.dart';
import '../features/topic/topic_list_page.dart';

GoRouter createAppRouter() {
  return GoRouter(
    initialLocation: '/home',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AdaptiveShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) => const HomeBranch(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/ranking',
                builder: (context, state) => const RankingBranch(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/me',
                builder: (context, state) => const MeBranch(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/search',
        builder: (context, state) {
          final q = state.uri.queryParameters['q'];
          final type = state.uri.queryParameters['type'];
          return SearchPage(
            initialQuery: q,
            initialType: type,
            onOpenMovie: (id) => context.push('/movie/$id'),
            onOpenDiscover: () => context.push('/discover'),
          );
        },
      ),
      GoRoute(
        path: '/discover',
        builder: (context, state) => DiscoverPage(
          onOpenMovie: (id) => context.push('/movie/$id'),
        ),
      ),
      GoRoute(
        path: '/topic',
        builder: (context, state) => TopicListPage(
          onOpenTopic: (id) => context.push('/topic/$id'),
        ),
      ),
      GoRoute(
        path: '/topic/:id',
        builder: (context, state) => TopicDetailPage(
          columnId: state.pathParameters['id']!,
          onOpenMovie: (id) => context.push('/movie/$id'),
        ),
      ),
      GoRoute(
        path: '/movie/:id',
        builder: (context, state) => MovieDetailPage(
          movieId: state.pathParameters['id']!,
          onOpenMovie: (id) => context.push('/movie/$id'),
          onOpenSearch: ({q, type}) {
            final params = <String, String>{};
            if (q != null && q.isNotEmpty) params['q'] = q;
            if (type != null && type.isNotEmpty) params['type'] = type;
            final uri = Uri(path: '/search', queryParameters: params.isEmpty ? null : params);
            context.push(uri.toString());
          },
        ),
      ),
      GoRoute(
        path: '/favorites',
        builder: (context, state) => FavoritesPage(
          onOpenMovie: (id) => context.push('/movie/$id'),
        ),
      ),
      GoRoute(
        path: '/history',
        builder: (context, state) => HistoryPage(
          onOpenMovie: (id) => context.push('/movie/$id'),
        ),
      ),
      GoRoute(
        path: '/player-settings',
        builder: (context, state) => const PlayerSettingsPage(),
      ),
      GoRoute(
        path: '/live-tv',
        builder: (context, state) => const LiveTvPage(),
      ),
    ],
  );
}
