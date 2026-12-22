import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/adaptive/adaptive_page.dart';
import '../../core/adaptive/adaptive_scope.dart';
import '../../core/theme/meimei_palette.dart';
import '../../data/models/movie_models.dart';
import '../../data/movie_api.dart';
import '../../state/favorite_seen_store.dart';
import '../../widgets/async_body.dart';
import '../../widgets/movie_card.dart';

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key, required this.onOpenMovie});

  final ValueChanged<String> onOpenMovie;

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  static const _types = ['全部', '电影', '电视剧', '动漫', '综艺'];
  static const _typeKeywords = {
    '电影': ['片', '电影'],
    '电视剧': ['剧'],
    '动漫': ['动漫', '动画'],
    '综艺': ['综艺'],
  };

  bool _loading = true;
  String? _error;
  List<Movie> _list = [];
  bool _editMode = false;
  String _activeType = '全部';
  bool _onlyUpdates = false;
  int _page = 1;
  bool _hasMore = true;
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool reset = true}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _page = 1;
        _hasMore = true;
        _list = [];
      });
    } else {
      if (!_hasMore || _loadingMore) return;
      setState(() => _loadingMore = true);
    }

    try {
      final page = reset ? 1 : _page + 1;
      final res = await context.read<MovieApi>().getFavoriteList(
            page: page,
            limit: 30,
          );
      if (!mounted) return;
      setState(() {
        if (reset) {
          _list = res.list;
        } else {
          _list = [..._list, ...res.list];
        }
        _page = page;
        _hasMore = _list.length < res.total && res.list.isNotEmpty;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = '$e';
      });
    }
  }

  List<Movie> get _displayed {
    final seen = context.read<FavoriteSeenStore>();
    var list = _list;
    if (_activeType != '全部') {
      final keywords = _typeKeywords[_activeType] ?? const <String>[];
      list = list
          .where(
            (m) => m.categories.any(
              (c) => keywords.any((k) => c.name.contains(k)),
            ),
          )
          .toList();
    }
    if (_onlyUpdates) {
      list = list
          .where((m) => seen.hasUpdate(m.id, m.latestEpisode))
          .toList();
    }
    list = [...list]..sort((a, b) {
        final au = seen.hasUpdate(a.id, a.latestEpisode) ? 1 : 0;
        final bu = seen.hasUpdate(b.id, b.latestEpisode) ? 1 : 0;
        return bu.compareTo(au);
      });
    return list;
  }

  int _updateCount(FavoriteSeenStore seen) =>
      _list.where((m) => seen.hasUpdate(m.id, m.latestEpisode)).length;

  Future<void> _remove(Movie movie) async {
    await context.read<MovieApi>().removeFavorite(movie.id);
    setState(() => _list = _list.where((e) => e.id != movie.id).toList());
  }

  @override
  Widget build(BuildContext context) {
    final seen = context.watch<FavoriteSeenStore>();
    final metrics = AdaptiveScope.of(context);
    final cols = metrics.movieGridColumns;
    final pad = metrics.pagePadding;
    final colors = MeimeiPalette.of(context);
    final displayed = _loading ? const <Movie>[] : _displayed;
    final updateCount = _updateCount(seen);

    return Scaffold(
      backgroundColor: colors.bgPrimary,
      appBar: AppBar(
        title: const Text('我的收藏'),
        backgroundColor: colors.bgPrimary,
        actions: [
          if (_list.isNotEmpty)
            TextButton(
              onPressed: () => setState(() => _editMode = !_editMode),
              child: Text(_editMode ? '完成' : '编辑'),
            ),
        ],
      ),
      body: AdaptivePageFrame(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            SingleChildScrollView(
              scrollDirection: .horizontal,
              padding: EdgeInsets.fromLTRB(pad, 0, pad, 8),
              child: Row(
                children: [
                  for (final t in _types)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(t),
                        selected: _activeType == t && !_onlyUpdates,
                        onSelected: (_) => setState(() {
                          _activeType = t;
                          _onlyUpdates = false;
                        }),
                      ),
                    ),
                  FilterChip(
                    label: Text(updateCount > 0 ? '有更新 $updateCount' : '有更新'),
                    selected: _onlyUpdates,
                    onSelected: (_) =>
                        setState(() => _onlyUpdates = !_onlyUpdates),
                  ),
                ],
              ),
            ),
            Expanded(
              child: AsyncBody(
                loading: _loading,
                error: _error,
                isEmpty: displayed.isEmpty,
                emptyMessage: _onlyUpdates ? '暂时没有更新' : '暂无收藏',
                onRetry: _load,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n.metrics.pixels > n.metrics.maxScrollExtent - 240) {
                      _load(reset: false);
                    }
                    return false;
                  },
                  child: RefreshIndicator(
                    onRefresh: () => _load(),
                    color: colors.accent,
                    child: GridView.builder(
                      padding: EdgeInsets.all(pad),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 10,
                        childAspectRatio: 0.55,
                      ),
                      itemCount: displayed.length + (_loadingMore ? 1 : 0),
                      itemBuilder: (context, i) {
                        if (i >= displayed.length) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        final m = displayed[i];
                        return MovieCard(
                          movie: m,
                          editing: _editMode,
                          showUpdateBadge:
                              seen.hasUpdate(m.id, m.latestEpisode),
                          onRemove: () => _remove(m),
                          onTap: () {
                            if (_editMode) return;
                          seen.markSeen(m.id, m.latestEpisode);
                          widget.onOpenMovie(m.id);
                        },
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          if (!_loading && displayed.isEmpty && _onlyUpdates)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: TextButton(
                onPressed: () => setState(() => _onlyUpdates = false),
                child: const Text('看全部收藏'),
              ),
            ),
          if (!_loading && displayed.isEmpty && !_onlyUpdates && _error == null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: TextButton(
                onPressed: () => context.go('/home'),
                child: const Text('去首页看看'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
