import 'dart:ui' show FontFeature;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/adaptive/adaptive_page.dart';
import '../../core/adaptive/adaptive_scope.dart';
import '../../core/theme/meimei_palette.dart';
import '../../data/models/movie_models.dart';
import '../../data/movie_api.dart';
import '../../widgets/async_body.dart';
import '../../widgets/default_poster.dart';

class RankingPage extends StatefulWidget {
  const RankingPage({
    super.key,
    required this.onOpenMovie,
    required this.onOpenSearch,
  });

  final ValueChanged<String> onOpenMovie;
  final VoidCallback onOpenSearch;

  @override
  State<RankingPage> createState() => _RankingPageState();
}

class _RankingPageState extends State<RankingPage> {
  // Labels aligned with H5 ranking page.
  static const _types = [
    ('film', '影视'),
    ('tv', '剧集'),
    ('anime', '动漫'),
    ('variety', '综艺'),
  ];
  static const _ranks = [
    ('update', '排行'),
    ('hot', '热门'),
    ('rating', '口碑'),
    ('new', '新片'),
  ];

  String _type = 'film';
  String _rank = 'hot';
  int _page = 1;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  final List<Movie> _list = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  Future<void> _reload() async {
    setState(() {
      _page = 1;
      _hasMore = true;
      _loading = true;
      _error = null;
      _list.clear();
    });
    await _fetch();
  }

  Future<void> _fetch() async {
    try {
      final res = await context.read<MovieApi>().getRanking(
            page: _page,
            size: 20,
            type: _type,
            rank: _rank,
          );
      if (!mounted) return;
      setState(() {
        _list.addAll(res.list);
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

  Future<void> _loadMore() async {
    if (!_hasMore || _loadingMore || _loading) return;
    setState(() {
      _loadingMore = true;
      _page += 1;
    });
    await _fetch();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    final pad = AdaptiveScope.of(context).pagePadding;

    return ColoredBox(
      color: colors.bgPrimary,
      child: AdaptivePageFrame(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            SafeArea(
              bottom: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(pad, 8, pad, 8),
                child: Row(
                children: [
                  Text(
                    '排行榜',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: .w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Material(
                      color: colors.bgSecondary,
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        onTap: widget.onOpenSearch,
                        borderRadius: BorderRadius.circular(20),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.search,
                                size: 18,
                                color: colors.textSecondary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '搜片名、演员、导演',
                                  maxLines: 1,
                                  overflow: .ellipsis,
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: .horizontal,
              padding: EdgeInsets.symmetric(horizontal: pad),
              itemCount: _types.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final t = _types[i];
                final selected = _type == t.$1;
                return ChoiceChip(
                  label: Text(t.$2),
                  selected: selected,
                  showCheckmark: false,
                  onSelected: (_) {
                    if (_type == t.$1) return;
                    setState(() => _type = t.$1);
                    _reload();
                  },
                  labelStyle: TextStyle(
                    color: selected ? Colors.white : colors.textSecondary,
                    fontWeight: selected ? .w600 : .w400,
                    fontSize: 13,
                  ),
                  selectedColor: colors.accent,
                  backgroundColor: colors.bgSecondary,
                  side: BorderSide.none,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  visualDensity: .compact,
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: .horizontal,
              padding: EdgeInsets.symmetric(horizontal: pad),
              itemCount: _ranks.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final r = _ranks[i];
                final selected = _rank == r.$1;
                return FilterChip(
                  label: Text(r.$2),
                  selected: selected,
                  showCheckmark: false,
                  onSelected: (_) {
                    if (_rank == r.$1) return;
                    setState(() => _rank = r.$1);
                    _reload();
                  },
                  labelStyle: TextStyle(
                    color: selected ? colors.accent : colors.textSecondary,
                    fontWeight: selected ? .w600 : .w400,
                    fontSize: 13,
                  ),
                  selectedColor: colors.accent.withValues(alpha: 0.1),
                  backgroundColor: Colors.transparent,
                  side: BorderSide(
                    color: selected ? colors.accent : colors.border,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  visualDensity: .compact,
                );
              },
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: AsyncBody(
              loading: _loading,
              error: _error,
              isEmpty: _list.isEmpty,
              onRetry: _reload,
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n.metrics.pixels > n.metrics.maxScrollExtent - 240) {
                    _loadMore();
                  }
                  return false;
                },
                child: RefreshIndicator(
                  onRefresh: _reload,
                  color: colors.accent,
                  child: ListView.separated(
                    padding: EdgeInsets.fromLTRB(pad, 8, pad, 24),
                    itemCount: _list.length + 1,
                    separatorBuilder: (_, __) => Divider(
                      height: 1,
                      color: colors.border.withValues(alpha: 0.5),
                    ),
                    itemBuilder: (context, i) {
                      if (i >= _list.length) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: _loadingMore
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(
                                    _hasMore ? '上拉加载更多' : '已经到底了',
                                    style: TextStyle(
                                      color: colors.textTertiary,
                                      fontSize: 12,
                                    ),
                                  ),
                          ),
                        );
                      }
                      final m = _list[i];
                      final rank = m.rank ?? (i + 1);
                      return _RankRow(
                        movie: m,
                        rank: rank,
                        onTap: () => widget.onOpenMovie(m.id),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          ],
        ),
      ),
    );
  }
}

class _RankRow extends StatelessWidget {
  const _RankRow({
    required this.movie,
    required this.rank,
    required this.onTap,
  });

  final Movie movie;
  final int rank;
  final VoidCallback onTap;

  Color _rankColor(MeimeiPalette colors) {
    if (rank == 1) return colors.accent;
    if (rank == 2) return const Color(0xFFD09A6E);
    if (rank == 3) return const Color(0xFFC4A574);
    return colors.textTertiary;
  }

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    final meta = movie.categories.map((c) => c.name).where((e) => e.isNotEmpty);
    final metaText = meta.take(4).join(' · ');
    final score = movie.displayScore;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Text(
                '$rank',
                textAlign: .center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: .w700,
                  color: _rankColor(colors),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 56,
                height: 78,
                child: movie.coverUrl == null || movie.coverUrl!.isEmpty
                    ? const DefaultPoster()
                    : CachedNetworkImage(
                        imageUrl: movie.coverUrl!,
                        fit: .cover,
                        placeholder: (_, __) => const DefaultPoster(),
                        errorWidget: (_, __, ___) => const DefaultPoster(),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Text(
                    movie.title,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: .w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  if (metaText.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      metaText,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                  if (score != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      score.toStringAsFixed(1),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: .w600,
                        color: colors.accent,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: colors.textTertiary, size: 20),
          ],
        ),
      ),
    );
  }
}
