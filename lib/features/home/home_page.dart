import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/adaptive/adaptive_scope.dart';
import '../../core/adaptive/form_factor.dart';
import '../../core/theme/meimei_palette.dart';
import '../../data/models/movie_models.dart';
import '../../data/movie_api.dart';
import '../../state/history_store.dart';
import '../../widgets/async_body.dart';
import '../../widgets/default_poster.dart';
import '../../widgets/skeleton.dart';

/// Home — phone keeps H5 visual density; tablet/TV/desktop use [AdaptiveMetrics].
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.onOpenSearch,
    required this.onOpenMovie,
    required this.onOpenTopicList,
    required this.onOpenTopic,
    required this.onOpenHistory,
    required this.onOpenRanking,
  });

  final VoidCallback onOpenSearch;
  final ValueChanged<String> onOpenMovie;
  final VoidCallback onOpenTopicList;
  final ValueChanged<String> onOpenTopic;
  final VoidCallback onOpenHistory;
  final VoidCallback onOpenRanking;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _scrollController = ScrollController();

  bool _loading = true;
  String? _error;
  bool _navSolid = false;
  List<Movie> _banners = [];
  List<Movie> _hot = [];
  List<Movie> _recommend = [];
  List<Movie> _anime = [];
  List<ColumnCard> _columns = [];

  static const _sheetOverlap = 24.0;
  static const _sheetRadius = 20.0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<HistoryStore>().syncFromCloud();
      _load();
    });
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    final solid = _scrollController.offset > 220 || _banners.isEmpty;
    if (solid != _navSolid) setState(() => _navSolid = solid);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = context.read<MovieApi>();
      final home = await api.getHomeRecommend();
      final columns = await api.getColumnList(page: 1, size: 8);
      final anime = home.anime.isNotEmpty
          ? home.anime
          : home.banners
              .where(
                (m) => m.categories
                    .any((c) => RegExp(r'动漫|动画').hasMatch(c.name)),
              )
              .toList();
      if (!mounted) return;
      setState(() {
        _banners = home.banners;
        _hot = home.hot.take(3).toList();
        _recommend = home.recommend.take(10).toList();
        _anime = anime.take(6).toList();
        _columns = columns.list;
        _loading = false;
        _navSolid = home.banners.isEmpty ||
            (_scrollController.hasClients && _scrollController.offset > 220);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
        _navSolid = true;
      });
    }
  }

  bool get _hasContent =>
      _banners.isNotEmpty ||
      _hot.isNotEmpty ||
      _recommend.isNotEmpty ||
      _anime.isNotEmpty ||
      _columns.isNotEmpty;

  bool get _navIsSolid =>
      _navSolid || (!_loading && _banners.isEmpty);

  @override
  Widget build(BuildContext context) {
    final history = context.watch<HistoryStore>();
    final continueList = history.continueWatching;
    final colors = MeimeiPalette.of(context);
    final metrics = AdaptiveScope.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final width = MediaQuery.sizeOf(context).width;
    final hasBanner = _banners.isNotEmpty;
    final showBannerChrome = hasBanner || (_loading && !_hasContent);
    final bannerH = metrics.bannerHeightForWidth(width);

    return ColoredBox(
      color: showBannerChrome ? const Color(0xFF2D2320) : colors.bgPrimary,
      child: Stack(
        children: [
          RefreshIndicator(
            color: colors.accent,
            displacement: topInset + 52,
            onRefresh: () async {
              await history.syncFromCloud();
              await _load();
            },
            child: AsyncBody(
              loading: _loading,
              error: _error,
              // 加载中只看服务器内容；有观看历史也要显示骨架屏。
              isEmpty: !_hasContent && (_loading || continueList.isEmpty),
              onRetry: _load,
              skeleton: HomePageSkeleton(showContinue: continueList.isNotEmpty),
              child: CustomScrollView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                clipBehavior: .none,
                slivers: [
                  // Banner layout height is shorter than paint height so the
                  // cream sheet can sit on top with rounded corners (H5).
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: .stretch,
                      children: [
                        if (hasBanner)
                          SizedBox(
                            height: bannerH - _sheetOverlap,
                            child: Stack(
                              clipBehavior: .none,
                              children: [
                                Positioned(
                                  top: 0,
                                  left: 0,
                                  right: 0,
                                  height: bannerH,
                                  child: _BannerCarousel(
                                    movies: _banners,
                                    sheetOverlap: _sheetOverlap,
                                    onTap: (m) => widget.onOpenMovie(m.id),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          SizedBox(height: topInset + 52),
                        Material(
                          color: colors.bgPrimary,
                          elevation: 0,
                          shadowColor: Colors.transparent,
                          borderRadius: hasBanner
                              ? const BorderRadius.vertical(
                                  top: Radius.circular(_sheetRadius),
                                )
                              : null,
                          clipBehavior: hasBanner ? .antiAlias : .none,
                          child: Column(
                            crossAxisAlignment: .stretch,
                            children: [
                              if (continueList.isNotEmpty)
                                _ContinueSection(
                                  items: continueList,
                                  onOpenHistory: widget.onOpenHistory,
                                  onOpenMovie: widget.onOpenMovie,
                                  first: true,
                                ),
                              if (_hot.isNotEmpty)
                                _DramaSection(
                                  movies: _hot,
                                  onOpen: widget.onOpenMovie,
                                  onMore: widget.onOpenRanking,
                                  first: continueList.isEmpty,
                                ),
                              if (_recommend.isNotEmpty)
                                _TodaySection(
                                  movies: _recommend,
                                  onOpen: widget.onOpenMovie,
                                  onMore: widget.onOpenRanking,
                                  first: continueList.isEmpty && _hot.isEmpty,
                                ),
                              _ColumnSection(
                                columns: _columns,
                                onMore: widget.onOpenTopicList,
                                onOpen: widget.onOpenTopic,
                                first: continueList.isEmpty &&
                                    _hot.isEmpty &&
                                    _recommend.isEmpty,
                                last: _anime.isEmpty,
                              ),
                              if (_anime.isNotEmpty)
                                _AnimeSection(
                                  movies: _anime,
                                  onOpen: widget.onOpenMovie,
                                  onMore: widget.onOpenRanking,
                                ),
                              const SizedBox(height: 28),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _HomeNav(solid: _navIsSolid, onSearch: widget.onOpenSearch),
          ),
        ],
      ),
    );
  }
}

// ── shared bits ──────────────────────────────────────────────────────────────

class _Cover extends StatelessWidget {
  const _Cover({
    this.url,
    this.borderRadius = 0,
  });

  final String? url;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final image = url == null || url!.isEmpty
        ? const DefaultPoster()
        : CachedNetworkImage(
            imageUrl: url!,
            fit: .cover,
            width: double.infinity,
            height: double.infinity,
            placeholder: (_, _) => const DefaultPoster(),
            errorWidget: (_, _, _) => const DefaultPoster(),
          );
    if (borderRadius <= 0) return image;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: image,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.onMore,
    this.moreLabel = '更多',
  });

  final String title;
  final VoidCallback? onMore;
  final String moreLabel;

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 11), // 22rpx
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 17, // 34rpx
                fontWeight: .w700,
                color: colors.textPrimary,
                height: 1.2,
              ),
            ),
          ),
          if (onMore != null)
            GestureDetector(
              onTap: onMore,
              behavior: .opaque,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Text(
                    moreLabel,
                    style: TextStyle(
                      fontSize: 12, // 24rpx
                      color: colors.textSecondary,
                    ),
                  ),
                  Text(
                    '›',
                    style: TextStyle(
                      fontSize: 14,
                      height: 1,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.child,
    this.first = false,
    this.last = false,
  });

  final Widget child;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final pad = AdaptiveScope.of(context).pagePadding;
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 18, pad, last ? 0 : 0),
      child: child,
    );
  }
}

String _synopsisOf(Movie m, {int max = 36}) {
  final text = (m.blurb ?? m.description ?? '').trim();
  if (text.isEmpty) return '';
  return text.length > max ? '${text.substring(0, max)}…' : text;
}

String? _scoreOf(Movie m) {
  final s = m.displayScore;
  if (s == null) return null;
  return s.toStringAsFixed(1);
}

// ── nav ──────────────────────────────────────────────────────────────────────

class _HomeNav extends StatelessWidget {
  const _HomeNav({required this.solid, required this.onSearch});

  final bool solid;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
      decoration: BoxDecoration(
        color: solid ? const Color(0xF0FDF8F3) : Colors.transparent,
        boxShadow: solid
            ? const [
                BoxShadow(
                  color: Color(0xE6F8EFE0),
                  blurRadius: 9,
                  offset: Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: SizedBox(
        height: 40, // ~72rpx bar
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14), // 28rpx
          child: Row(
            children: [
              Text(
                '梅梅',
                style: TextStyle(
                  fontSize: 17, // 34rpx
                  fontWeight: .w700,
                  letterSpacing: 1,
                  color: solid ? colors.textPrimary : Colors.white,
                  shadows: solid
                      ? null
                      : const [
                          Shadow(
                            color: Color(0x47000000),
                            blurRadius: 4,
                            offset: Offset(0, 1),
                          ),
                        ],
                ),
              ),
              const SizedBox(width: 10),
              if (solid)
                Expanded(
                  child: GestureDetector(
                    onTap: onSearch,
                    child: Container(
                      height: 32, // 64rpx
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3EBE1),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: const Color(0xF2E8DCD0)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.search, size: 16, color: Color(0xFF8B7355)),
                          SizedBox(width: 6),
                          Text(
                            '搜一下',
                            style: TextStyle(
                              color: Color(0xFFD4C4B0),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else ...[
                const Spacer(),
                GestureDetector(
                  onTap: onSearch,
                  child: Container(
                    width: 34, // 68rpx
                    height: 34,
                    decoration: const BoxDecoration(
                      shape: .circle,
                      color: Color(0x472D2320),
                    ),
                    child: const Icon(Icons.search, size: 18, color: Colors.white),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ── banner ───────────────────────────────────────────────────────────────────

class _BannerCarousel extends StatefulWidget {
  const _BannerCarousel({
    required this.movies,
    required this.onTap,
    required this.sheetOverlap,
  });

  final List<Movie> movies;
  final ValueChanged<Movie> onTap;
  final double sheetOverlap;

  @override
  State<_BannerCarousel> createState() => _BannerCarouselState();
}

class _BannerCarouselState extends State<_BannerCarousel> {
  final _controller = PageController();
  Timer? _autoplay;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _restartAutoplay();
  }

  @override
  void didUpdateWidget(covariant _BannerCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.movies.length != widget.movies.length) _restartAutoplay();
  }

  @override
  void dispose() {
    _autoplay?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _restartAutoplay() {
    _autoplay?.cancel();
    if (widget.movies.length <= 1) return;
    _autoplay = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!_controller.hasClients) return;
      final next = (_index + 1) % widget.movies.length;
      _controller.animateToPage(
        next,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    return Stack(
      fit: .expand,
      children: [
        PageView.builder(
          controller: _controller,
          itemCount: widget.movies.length,
          onPageChanged: (i) => setState(() => _index = i),
          itemBuilder: (context, i) {
            final m = widget.movies[i];
            final synopsis = _synopsisOf(m);
            return GestureDetector(
              onTap: () => widget.onTap(m),
              child: Stack(
                fit: .expand,
                children: [
                  _Cover(
                    url: m.backdropUrl ?? m.posterUrl,
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: .bottomCenter,
                        end: .topCenter,
                        colors: [
                          Color(0xD12D2320),
                          Color(0x4D2D2320),
                          Color(0x1F2D2320),
                          Color(0x002D2320),
                        ],
                        stops: [0.0, 0.40, 0.58, 0.76],
                      ),
                    ),
                  ),
                  // Leave room for sheet overlap (H5 bottom: 88rpx).
                  Positioned(
                    left: 18, // 36rpx
                    right: 18,
                    bottom: 44, // 88rpx
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Text(
                          m.title,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22, // 44rpx
                            fontWeight: .w700,
                            height: 1.2,
                            shadows: [
                              Shadow(
                                color: Color(0x4D000000),
                                blurRadius: 6,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                        if (synopsis.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            synopsis,
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: const TextStyle(
                              color: Color(0xE0FFFFFF),
                              fontSize: 12, // 24rpx
                              height: 1.4,
                            ),
                          ),
                        ],
                        const SizedBox(height: 11), // 22rpx
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16, // 32rpx
                            vertical: 7, // 14rpx
                          ),
                          decoration: BoxDecoration(
                            color: colors.accent,
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: [
                              BoxShadow(
                                color: colors.accent.withValues(alpha: 0.35),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: const Row(
                            mainAxisSize: .min,
                            children: [
                              Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 16,
                              ),
                              SizedBox(width: 4),
                              Text(
                                '立即观看',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13, // 26rpx
                                  fontWeight: .w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        Positioned(
          left: 0,
          right: 0,
          // Sit just above the sheet overlap.
          bottom: widget.sheetOverlap + 10,
          child: Row(
            mainAxisAlignment: .center,
            children: List.generate(
              widget.movies.length.clamp(0, 8),
              (i) => Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  shape: .circle,
                  color: i == _index
                      ? colors.accent
                      : Colors.white.withValues(alpha: 0.45),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ── continue ─────────────────────────────────────────────────────────────────

class _ContinueSection extends StatelessWidget {
  const _ContinueSection({
    required this.items,
    required this.onOpenHistory,
    required this.onOpenMovie,
    this.first = false,
  });

  final List<HistoryItem> items;
  final VoidCallback onOpenHistory;
  final ValueChanged<String> onOpenMovie;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    final metrics = AdaptiveScope.of(context);
    final itemW = metrics.posterRailItemWidth;
    // Phone: 100×150 poster + ~30 meta ≈ H5 180 rail height.
    final railH = metrics.posterRailHeight(itemWidth: itemW, metaHeight: 30);
    return _Section(
      first: first,
      child: Column(
        crossAxisAlignment: .start,
        children: [
          _SectionHeader(
            title: '继续观看',
            moreLabel: '全部',
            onMore: onOpenHistory,
          ),
          SizedBox(
            // Poster Expanded — never sum magic heights against Text metrics.
            height: railH,
            child: ListView.separated(
              scrollDirection: .horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => SizedBox(width: metrics.railGap),
              itemBuilder: (context, i) {
                final item = items[i];
                final pct = item.duration > 0
                    ? (item.progress / item.duration).clamp(0.0, 1.0)
                    : 0.0;
                final pctLabel =
                    item.duration > 0 ? '${(pct * 100).round()}%' : '';
                return GestureDetector(
                  onTap: () => onOpenMovie(item.id),
                  child: SizedBox(
                    width: itemW,
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Stack(
                              fit: .expand,
                              children: [
                                _Cover(url: item.coverUrl),
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  child: LinearProgressIndicator(
                                    value: pct < 0.04 ? 0.04 : pct,
                                    minHeight: 3,
                                    backgroundColor:
                                        Colors.white.withValues(alpha: 0.28),
                                    color: const Color(0xFFE88F9B),
                                  ),
                                ),
                                if (pctLabel.isNotEmpty)
                                  Positioned(
                                    right: 5,
                                    bottom: 7,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.45),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        pctLabel,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 9,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: TextStyle(
                            fontSize: 12 * metrics.densityScale,
                            height: 1.2,
                            fontWeight: .w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          item.episodeName,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: TextStyle(
                            fontSize: 10 * metrics.densityScale,
                            height: 1.2,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ── drama ────────────────────────────────────────────────────────────────────

class _DramaSection extends StatelessWidget {
  const _DramaSection({
    required this.movies,
    required this.onOpen,
    required this.onMore,
    this.first = false,
  });

  final List<Movie> movies;
  final ValueChanged<String> onOpen;
  final VoidCallback onMore;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    return _Section(
      first: first,
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          _SectionHeader(title: '高分剧集', onMore: onMore),
          for (var i = 0; i < movies.length; i++) ...[
            if (i > 0) const SizedBox(height: 7), // 14rpx gap
            _DramaCard(
              movie: movies[i],
              colors: colors,
              onTap: () => onOpen(movies[i].id),
            ),
          ],
        ],
      ),
    );
  }
}

class _DramaCard extends StatelessWidget {
  const _DramaCard({
    required this.movie,
    required this.colors,
    required this.onTap,
  });

  final Movie movie;
  final MeimeiPalette colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final metrics = AdaptiveScope.of(context);
    final score = _scoreOf(movie);
    final synopsis = _synopsisOf(movie);
    final tags = movie.categories.take(2).map((c) => c.name).toList();

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(7, 6, 7, 6),
        decoration: BoxDecoration(
          color: const Color(0xFFF7F0E6),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: const Color(0xB3E8DCD0)),
        ),
        child: Row(
          crossAxisAlignment: .center,
          children: [
            SizedBox(
              width: metrics.dramaPosterWidth,
              height: metrics.dramaPosterHeight,
              child: _Cover(url: movie.coverUrl, borderRadius: 6),
            ),
            SizedBox(width: metrics.railGap),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                mainAxisAlignment: .center,
                children: [
                  Text(
                    movie.title,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: TextStyle(
                      fontSize: 14, // 28rpx
                      fontWeight: .w700,
                      color: colors.textPrimary,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (score != null) ...[
                        Icon(Icons.star_rounded, size: 12, color: colors.accent),
                        const SizedBox(width: 2),
                        Text(
                          score,
                          style: TextStyle(
                            fontSize: 11, // 22rpx
                            fontWeight: .w600,
                            color: colors.accent,
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (movie.year.isNotEmpty)
                        Text(
                          movie.year,
                          style: TextStyle(
                            fontSize: 10, // 20rpx
                            color: colors.textTertiary,
                          ),
                        ),
                    ],
                  ),
                  if (tags.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final tag in tags)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0x1A8B7355),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              tag,
                              style: TextStyle(
                                fontSize: 9, // 18rpx
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (synopsis.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      synopsis,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: TextStyle(
                        fontSize: 10, // 20rpx
                        height: 1.4,
                        color: colors.textTertiary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── today / classic movies ───────────────────────────────────────────────────

class _TodaySection extends StatelessWidget {
  const _TodaySection({
    required this.movies,
    required this.onOpen,
    required this.onMore,
    this.first = false,
  });

  final List<Movie> movies;
  final ValueChanged<String> onOpen;
  final VoidCallback onMore;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    final metrics = AdaptiveScope.of(context);
    final itemW = metrics.classicRailItemWidth;
    // Phone: 120×180 poster + ~32 meta ≈ H5 212 rail height.
    final railH = metrics.posterRailHeight(itemWidth: itemW, metaHeight: 32);
    return _Section(
      first: first,
      child: Column(
        crossAxisAlignment: .start,
        children: [
          _SectionHeader(title: '经典电影', onMore: onMore),
          SizedBox(
            // Cross-axis must be bounded for horizontal ListView.
            // Poster uses Expanded so title/score line-height can't overflow.
            height: railH,
            child: ListView.separated(
              scrollDirection: .horizontal,
              itemCount: movies.length,
              separatorBuilder: (_, _) =>
                  SizedBox(width: metrics.railGap + 1),
              itemBuilder: (context, i) {
                final m = movies[i];
                final score = _scoreOf(m);
                return GestureDetector(
                  onTap: () => onOpen(m.id),
                  child: SizedBox(
                    width: itemW,
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Expanded(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x142D2320),
                                  blurRadius: 7,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: _Cover(
                              url: m.coverUrl,
                              borderRadius: 10,
                            ),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: Text(
                            m.title,
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: TextStyle(
                              fontSize: 13 * metrics.densityScale,
                              height: 1.2,
                              fontWeight: .w600,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        if (score != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(2, 3, 2, 0),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.star_rounded,
                                  size: 12,
                                  color: colors.accent,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  score,
                                  style: TextStyle(
                                    fontSize: 11 * metrics.densityScale,
                                    height: 1.2,
                                    fontWeight: .w600,
                                    color: colors.accent,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          const SizedBox(height: 15),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ── columns ──────────────────────────────────────────────────────────────────

class _ColumnSection extends StatelessWidget {
  const _ColumnSection({
    required this.columns,
    required this.onMore,
    required this.onOpen,
    this.first = false,
    this.last = false,
  });

  final List<ColumnCard> columns;
  final VoidCallback onMore;
  final ValueChanged<String> onOpen;
  final bool first;
  final bool last;

  String _preview(ColumnCard c) {
    if (c.previewTitles.isNotEmpty) {
      return c.previewTitles.take(2).join(' / ');
    }
    final sub = (c.subtitle ?? '').trim();
    return sub.isEmpty ? '有空翻翻' : sub;
  }

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    final metrics = AdaptiveScope.of(context);
    final cardW = metrics.columnCardWidth;
    final cardH = metrics.columnCardHeight;
    return _Section(
      first: first,
      last: last,
      child: Column(
        crossAxisAlignment: .start,
        children: [
          _SectionHeader(title: '经典栏目', onMore: onMore),
          if (columns.isNotEmpty)
            SizedBox(
              height: cardH,
              child: ListView.separated(
                scrollDirection: .horizontal,
                itemCount: columns.length,
                separatorBuilder: (_, _) => SizedBox(width: metrics.railGap),
                itemBuilder: (context, i) {
                  final c = columns[i];
                  return GestureDetector(
                    onTap: () => onOpen(c.id),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: SizedBox(
                        width: cardW,
                        height: cardH,
                        child: Stack(
                          fit: .expand,
                          children: [
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: .topLeft,
                                  end: .bottomRight,
                                  colors: [
                                    Color(0xFFC4A574),
                                    Color(0xFFE8B4A0),
                                  ],
                                ),
                              ),
                            ),
                            if ((c.coverUrl ?? '').isNotEmpty)
                              _Cover(url: c.coverUrl),
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: .topCenter,
                                  end: .bottomCenter,
                                  colors: [
                                    Color(0x26281C14),
                                    Color(0xC7281C14),
                                  ],
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
                              child: Column(
                                crossAxisAlignment: .start,
                                mainAxisAlignment: .end,
                                children: [
                                  if ((c.kindLabel ?? '').isNotEmpty)
                                    Text(
                                      c.kindLabel!,
                                      style: const TextStyle(
                                        fontSize: 9,
                                        color: Color(0xD9FFFFFF),
                                      ),
                                    ),
                                  Text(
                                    c.name,
                                    maxLines: 1,
                                    overflow: .ellipsis,
                                    style: TextStyle(
                                      fontSize: 14 * metrics.densityScale,
                                      fontWeight: .w700,
                                      color: Colors.white,
                                      height: 1.2,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _preview(c),
                                    maxLines: 1,
                                    overflow: .ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: Color(0xC7FFFFFF),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            )
          else
            GestureDetector(
              onTap: onMore,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(9),
                  gradient: const LinearGradient(
                    begin: .topLeft,
                    end: .bottomRight,
                    colors: [Color(0xFFF3E6D4), Color(0xFFF7EBE0)],
                  ),
                  border: Border.all(color: const Color(0xE6E8DCD0)),
                ),
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(
                      '地理 · 科教 · 纪实',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: .w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '有空翻翻以前的东西',
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.textSecondary,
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

// ── anime ────────────────────────────────────────────────────────────────────

class _AnimeSection extends StatelessWidget {
  const _AnimeSection({
    required this.movies,
    required this.onOpen,
    required this.onMore,
  });

  final List<Movie> movies;
  final ValueChanged<String> onOpen;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    final metrics = AdaptiveScope.of(context);
    final pad = metrics.pagePadding;
    final cols = metrics.homeAnimeColumns;
    final gap = metrics.formFactor == AppFormFactor.phone ? 14.0 : 16.0;
    final contentW = metrics.contentMaxWidth ?? metrics.size.width;
    final itemW = (contentW - pad * 2 - gap * (cols - 1)) / cols;
    // aspect-ratio 3/4 → height = width * 4/3; meta reserved below.
    final posterH = itemW * 4 / 3;
    const metaH = 42.0; // gap7 + title + score (fixed; poster Expanded)
    final itemH = posterH + metaH;

    return _Section(
      last: true,
      child: Column(
        crossAxisAlignment: .start,
        children: [
          _SectionHeader(title: '二次元', onMore: onMore),
          GridView.builder(
            shrinkWrap: true,
            // 嵌套滚动不要继承 MediaQuery 顶部 inset，否则标题和内容之间会空一大截。
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: movies.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              mainAxisSpacing: gap,
              crossAxisSpacing: gap,
              mainAxisExtent: itemH,
            ),
            itemBuilder: (context, i) {
              final m = movies[i];
              final score = _scoreOf(m);
              return GestureDetector(
                onTap: () => onOpen(m.id),
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Expanded(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(11),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x122D2320),
                              blurRadius: 7,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: _Cover(url: m.coverUrl, borderRadius: 11),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      m.title,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: TextStyle(
                        fontSize: 13 * metrics.densityScale,
                        fontWeight: .w600,
                        color: colors.textPrimary,
                        height: 1.2,
                      ),
                    ),
                    if (score != null) ...[
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(
                            Icons.star_rounded,
                            size: 12,
                            color: colors.accent,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            score,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: .w600,
                              color: colors.accent,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ] else
                      const SizedBox(height: 15),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
