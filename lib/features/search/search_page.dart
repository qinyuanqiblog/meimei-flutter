import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/adaptive/adaptive_scope.dart';
import '../../core/theme/meimei_palette.dart';
import '../../data/models/movie_models.dart';
import '../../data/movie_api.dart';
import '../../state/search_history_store.dart';
import '../../widgets/async_body.dart';
import '../../widgets/default_poster.dart';
import '../../widgets/movie_card.dart';

const _hotFallback = [
  '凡人修仙传',
  '流浪地球',
  '咒术回战',
  '鬼灭之刃',
  '名侦探柯南',
  '纪录片',
];

/// Search — phone keeps H5 density; rails use [AdaptiveMetrics] on large screens.
class SearchPage extends StatefulWidget {
  const SearchPage({
    super.key,
    this.initialQuery,
    this.initialType,
    required this.onOpenMovie,
    required this.onOpenDiscover,
  });

  final String? initialQuery;
  final String? initialType;
  final ValueChanged<String> onOpenMovie;
  final VoidCallback onOpenDiscover;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  late final TextEditingController _controller;
  late final ScrollController _scrollController;
  String _type = '';
  String _sortBy = 'hot';
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  List<Movie> _results = [];
  bool _searched = false;
  int _page = 1;
  int _total = 0;
  bool _hasMore = true;
  List<String> _hotKeywords = List.of(_hotFallback);
  List<Movie> _guessMovies = [];

  static const _pageSize = 30;
  static const _types = [
    ('', '全部'),
    ('film', '电影'),
    ('tv', '剧集'),
    ('anime', '动漫'),
    ('variety', '综艺'),
    ('doc', '纪录'),
  ];
  static const _sorts = [
    ('hot', '热门'),
    ('rating', '高分'),
    ('update', '最新'),
  ];

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery ?? '');
    _controller.addListener(() => setState(() {}));
    _scrollController = ScrollController()..addListener(_onScroll);
    _type = widget.initialType ?? '';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadIdle();
      if (_controller.text.trim().isNotEmpty || _type.isNotEmpty) {
        _search(reset: true);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_searched || _loading || _loadingMore || !_hasMore) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 240) {
      _search(reset: false);
    }
  }

  Future<void> _loadIdle() async {
    try {
      final res = await context.read<MovieApi>().getHomeRecommend();
      final titles = <String>{
        ...res.hot.map((m) => m.title),
        ...res.banners.map((m) => m.title),
        ...res.recommend.map((m) => m.title),
      }.where((t) => t.trim().isNotEmpty).take(10).toList();
      if (!mounted) return;
      setState(() {
        if (titles.isNotEmpty) _hotKeywords = titles;
        _guessMovies = (res.recommend.isNotEmpty ? res.recommend : res.hot)
            .take(8)
            .toList();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _hotKeywords = List.of(_hotFallback);
        _guessMovies = [];
      });
    }
  }

  List<String> _suggestions(List<String> history) {
    final q = _controller.text.trim().toLowerCase();
    final pool = {...history, ..._hotKeywords};
    if (q.isEmpty) return pool.take(8).toList();
    return pool
        .where((k) => k.toLowerCase().contains(q))
        .take(8)
        .toList();
  }

  String? get _apiType {
    if (_type == 'film' ||
        _type == 'tv' ||
        _type == 'anime' ||
        _type == 'variety') {
      return _type;
    }
    return null;
  }

  String? get _apiCategory {
    if (_type == 'doc') return '纪录';
    return null;
  }

  Future<void> _search({String? override, bool reset = true}) async {
    final q = (override ?? _controller.text).trim();
    if (override != null) _controller.text = q;

    final hasFilter = q.isNotEmpty || _type.isNotEmpty;
    if (!hasFilter) {
      setState(() {
        _searched = false;
        _results = [];
        _error = null;
        _total = 0;
        _hasMore = false;
        _loading = false;
        _loadingMore = false;
      });
      return;
    }

    if (_loading || (!reset && (_loadingMore || !_hasMore))) return;

    setState(() {
      _searched = true;
      _error = null;
      if (reset) {
        _loading = true;
        _page = 1;
        _hasMore = true;
      } else {
        _loadingMore = true;
      }
    });

    final searchHistory = context.read<SearchHistoryStore>();
    final api = context.read<MovieApi>();
    if (reset && q.isNotEmpty) await searchHistory.add(q);

    final page = reset ? 1 : _page + 1;
    try {
      final res = await api.getMovieList(
        page: page,
        size: _pageSize,
        keyword: q.isEmpty ? null : q,
        type: _apiType,
        category: _apiCategory,
        sortBy: _sortBy,
      );
      if (!mounted) return;
      setState(() {
        _page = page;
        _total = res.total;
        _results = reset ? res.list : [..._results, ...res.list];
        _hasMore = res.list.length >= _pageSize &&
            (_total <= 0 || _results.length < _total);
        _loading = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (reset) {
          _error = '网络异常';
          _results = [];
        }
      });
    }
  }

  void _clearKeyword() {
    _controller.clear();
    setState(() {
      if (_type.isEmpty) {
        _searched = false;
        _results = [];
        _error = null;
        _total = 0;
      }
    });
    if (_type.isNotEmpty) _search(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final history = context.watch<SearchHistoryStore>();
    final cols = AdaptiveScope.of(context).movieGridColumns.clamp(3, 6);
    final colors = MeimeiPalette.of(context);
    final suggestions = _suggestions(history.items);
    final showIdle = !_searched;
    final showSuggest =
        showIdle && _controller.text.trim().isNotEmpty && suggestions.isNotEmpty;

    return Scaffold(
      backgroundColor: colors.bgPrimary,
      body: Column(
        children: [
          _SearchHeader(
            colors: colors,
            controller: _controller,
            onBack: () => Navigator.of(context).maybePop(),
            onSearch: () => _search(reset: true),
            onClear: _clearKeyword,
            type: _type,
            sortBy: _sortBy,
            onType: (id) {
              setState(() => _type = id);
              if (_searched ||
                  _controller.text.trim().isNotEmpty ||
                  id.isNotEmpty) {
                _search(reset: true);
              } else {
                setState(() {
                  _searched = false;
                  _results = [];
                });
              }
            },
            onSort: (id) {
              setState(() => _sortBy = id);
              if (_searched) _search(reset: true);
            },
          ),
          Expanded(
            child: showIdle
                ? _IdlePane(
                    colors: colors,
                    showSuggestions: showSuggest,
                    suggestions: suggestions,
                    hotKeywords: _hotKeywords,
                    guessMovies: _guessMovies,
                    history: history.items,
                    onKeyword: (q) => _search(override: q, reset: true),
                    onClearHistory: history.clear,
                    onOpenMovie: widget.onOpenMovie,
                    onOpenDiscover: widget.onOpenDiscover,
                    onOpenRanking: () => context.go('/ranking'),
                  )
                : AsyncBody(
                    loading: _loading,
                    error: _error,
                    isEmpty: _results.isEmpty,
                    emptyMessage: '没有找到相关影片',
                    onRetry: () => _search(reset: true),
                    child: CustomScrollView(
                      controller: _scrollController,
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                          sliver: SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Text(
                                '找到 ${_total > 0 ? _total : _results.length} 部',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.textTertiary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          sliver: SliverGrid(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: cols,
                              mainAxisSpacing: 10,
                              crossAxisSpacing: 8,
                              childAspectRatio: 0.55,
                            ),
                            delegate: SliverChildBuilderDelegate(
                              (context, i) {
                                final m = _results[i];
                                return MovieCard(
                                  movie: m,
                                  onTap: () => widget.onOpenMovie(m.id),
                                );
                              },
                              childCount: _results.length,
                            ),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                            child: Center(
                              child: Text(
                                _loadingMore
                                    ? '加载中...'
                                    : _hasMore
                                        ? '上拉加载更多'
                                        : '已经到底了',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: colors.textTertiary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SearchHeader extends StatelessWidget {
  const _SearchHeader({
    required this.colors,
    required this.controller,
    required this.onBack,
    required this.onSearch,
    required this.onClear,
    required this.type,
    required this.sortBy,
    required this.onType,
    required this.onSort,
  });

  final MeimeiPalette colors;
  final TextEditingController controller;
  final VoidCallback onBack;
  final VoidCallback onSearch;
  final VoidCallback onClear;
  final String type;
  final String sortBy;
  final ValueChanged<String> onType;
  final ValueChanged<String> onSort;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.bgPrimary,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: colors.textPrimary.withValues(alpha: 0.04),
            ),
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              SizedBox(
                height: 48, // 96rpx
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 12, 0),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: onBack,
                        visualDensity: .compact,
                        icon: Icon(
                          Icons.chevron_left_rounded,
                          size: 28,
                          color: colors.textPrimary,
                        ),
                      ),
                      Expanded(
                        child: Container(
                          height: 36, // 72rpx
                          padding: const EdgeInsets.fromLTRB(12, 0, 10, 0),
                          decoration: BoxDecoration(
                            color: colors.bgCard,
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: [
                              BoxShadow(
                                color: colors.textPrimary.withValues(alpha: 0.06),
                                blurRadius: 6,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.search_rounded,
                                size: 18,
                                color: colors.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: TextField(
                                  controller: controller,
                                  autofocus: true,
                                  textInputAction: .search,
                                  onSubmitted: (_) => onSearch(),
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontSize: 13,
                                    height: 1.2,
                                  ),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    border: InputBorder.none,
                                    hintText: '搜片名、演员、导演',
                                    hintStyle: TextStyle(
                                      color: colors.textTertiary,
                                      fontSize: 13,
                                    ),
                                    contentPadding:
                                        const EdgeInsets.symmetric(vertical: 8),
                                  ),
                                ),
                              ),
                              if (controller.text.isNotEmpty)
                                GestureDetector(
                                  onTap: onClear,
                                  child: Container(
                                    width: 20,
                                    height: 20,
                                    decoration: BoxDecoration(
                                      color: colors.textPrimary
                                          .withValues(alpha: 0.08),
                                      shape: .circle,
                                    ),
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 12,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: onSearch,
                        child: Container(
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          alignment: .center,
                          decoration: BoxDecoration(
                            color: colors.accent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            '搜索',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: .w600,
                              height: 1,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: .horizontal,
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
                child: Row(
                  children: [
                    for (final t in _SearchPageState._types) ...[
                      _TypeChip(
                        label: t.$2,
                        active: type == t.$1,
                        colors: colors,
                        onTap: () => onType(t.$1),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Row(
                  children: [
                    for (final s in _SearchPageState._sorts) ...[
                      _SortChip(
                        label: s.$2,
                        active: sortBy == s.$1,
                        colors: colors,
                        onTap: () => onSort(s.$1),
                      ),
                      const SizedBox(width: 4),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TypeChip extends StatelessWidget {
  const _TypeChip({
    required this.label,
    required this.active,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool active;
  final MeimeiPalette colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? colors.accent
              : colors.textPrimary.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: active ? .w600 : .w400,
            color: active ? Colors.white : colors.textSecondary,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}

class _SortChip extends StatelessWidget {
  const _SortChip({
    required this.label,
    required this.active,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool active;
  final MeimeiPalette colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: active ? .w600 : .w400,
            color: active ? colors.accent : colors.textTertiary,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}

class _IdlePane extends StatelessWidget {
  const _IdlePane({
    required this.colors,
    required this.showSuggestions,
    required this.suggestions,
    required this.hotKeywords,
    required this.guessMovies,
    required this.history,
    required this.onKeyword,
    required this.onClearHistory,
    required this.onOpenMovie,
    required this.onOpenDiscover,
    required this.onOpenRanking,
  });

  final MeimeiPalette colors;
  final bool showSuggestions;
  final List<String> suggestions;
  final List<String> hotKeywords;
  final List<Movie> guessMovies;
  final List<String> history;
  final ValueChanged<String> onKeyword;
  final VoidCallback onClearHistory;
  final ValueChanged<String> onOpenMovie;
  final VoidCallback onOpenDiscover;
  final VoidCallback onOpenRanking;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        if (showSuggestions) ...[
          const SizedBox(height: 12),
          _sectionHeader('猜你想搜'),
          _keywordWrap(suggestions, hot: false),
        ],
        const SizedBox(height: 12),
        _sectionHeader(
          '热门搜索',
          action: _link('去发现', onOpenDiscover),
        ),
        _keywordWrap(hotKeywords, hot: true),
        if (guessMovies.isNotEmpty) ...[
          const SizedBox(height: 12),
          _sectionHeader(
            '猜你喜欢',
            action: _link('去排行', onOpenRanking),
          ),
          Builder(
            builder: (context) {
              final metrics = AdaptiveScope.of(context);
              final itemW = metrics.searchGuessRailWidth;
              // Phone: 80×120 poster + ~12 meta ≈ H5 132 rail height.
              final railH =
                  metrics.posterRailHeight(itemWidth: itemW, metaHeight: 12);
              return SizedBox(
                height: railH,
                child: ListView.separated(
                  scrollDirection: .horizontal,
                  itemCount: guessMovies.length,
                  separatorBuilder: (_, _) => SizedBox(width: metrics.railGap),
                  itemBuilder: (_, i) {
                    final m = guessMovies[i];
                    final url = m.coverUrl;
                    return GestureDetector(
                      onTap: () => onOpenMovie(m.id),
                      child: SizedBox(
                        width: itemW,
                        child: Column(
                          crossAxisAlignment: .start,
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: url == null || url.isEmpty
                                    ? const DefaultPoster()
                                    : CachedNetworkImage(
                                        imageUrl: url,
                                        fit: .cover,
                                        width: double.infinity,
                                        height: double.infinity,
                                        placeholder: (_, __) =>
                                            const DefaultPoster(),
                                        errorWidget: (_, __, ___) =>
                                            const DefaultPoster(),
                                      ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              m.title,
                              maxLines: 1,
                              overflow: .ellipsis,
                              style: TextStyle(
                                fontSize: 11 * metrics.densityScale,
                                height: 1.2,
                                color: colors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ],
        const SizedBox(height: 12),
        _sectionHeader(
          '搜索历史',
          action: history.isEmpty ? null : _clearLink(),
        ),
        if (history.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Column(
              children: [
                Text(
                  '还没有搜索历史',
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 6),
                Text(
                  '搜个片名，或去发现页逛逛',
                  style: TextStyle(color: colors.textTertiary, fontSize: 11),
                ),
                const SizedBox(height: 8),
                _link('去发现', onOpenDiscover),
              ],
            ),
          )
        else
          _keywordWrap(history, hot: false),
      ],
    );
  }

  Widget _sectionHeader(String title, {Widget? action}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontWeight: .w700,
                fontSize: 16,
                color: colors.textPrimary,
              ),
            ),
          ),
          if (action != null) action,
        ],
      ),
    );
  }

  Widget _link(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          color: colors.accent,
          fontWeight: .w500,
        ),
      ),
    );
  }

  Widget _clearLink() {
    return GestureDetector(
      onTap: onClearHistory,
      child: Text(
        '清空',
        style: TextStyle(fontSize: 13, color: colors.textTertiary),
      ),
    );
  }

  Widget _keywordWrap(List<String> items, {required bool hot}) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final q in items)
          GestureDetector(
            onTap: () => onKeyword(q),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: hot
                    ? const Color(0x1FE88F9B) // rgba(232,143,155,0.12)
                    : colors.textPrimary.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                q,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.2,
                  fontWeight: hot ? .w600 : .w400,
                  color: hot
                      ? const Color(0xFFC16D76)
                      : colors.textSecondary,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
