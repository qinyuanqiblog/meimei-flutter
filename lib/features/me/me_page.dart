import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/adaptive/adaptive_page.dart';
import '../../core/adaptive/adaptive_scope.dart';
import '../../core/theme/meimei_palette.dart';
import '../../data/models/movie_models.dart';
import '../../data/movie_api.dart';
import '../../state/history_store.dart';
import '../../state/theme_store.dart';
import '../../widgets/movie_card.dart';
import '../../widgets/poster_image.dart';

class MePage extends StatefulWidget {
  const MePage({
    super.key,
    required this.onOpenFavorites,
    required this.onOpenHistory,
    required this.onOpenMovie,
    required this.onOpenPlayerSettings,
    required this.onOpenLiveTv,
  });

  final VoidCallback onOpenFavorites;
  final VoidCallback onOpenHistory;
  final ValueChanged<String> onOpenMovie;
  final VoidCallback onOpenPlayerSettings;
  final VoidCallback onOpenLiveTv;

  @override
  State<MePage> createState() => _MePageState();
}

class _MePageState extends State<MePage> {
  List<Movie> _favorites = [];
  int _favoriteTotal = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    final history = context.read<HistoryStore>();
    final api = context.read<MovieApi>();
    await history.syncFromCloud();
    try {
      final fav = await api.getFavoriteList(limit: 6);
      if (!mounted) return;
      setState(() {
        _favorites = fav.list;
        _favoriteTotal = fav.total > 0 ? fav.total : fav.list.length;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _favorites = [];
        _favoriteTotal = 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final history = context.watch<HistoryStore>();
    final colors = MeimeiPalette.of(context);
    final latest = history.items.isEmpty ? null : history.items.first;
    final summary = '收藏 $_favoriteTotal 部 · 记录 ${history.items.length} 条';

    final metrics = AdaptiveScope.of(context);
    return RefreshIndicator(
      onRefresh: _refresh,
      color: colors.accent,
      child: AdaptivePageFrame(
        padding: EdgeInsets.fromLTRB(
          metrics.pagePadding,
          12,
          metrics.pagePadding,
          24,
        ),
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            SafeArea(
              bottom: false,
              child: Container(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  begin: .topLeft,
                  end: .bottomRight,
                  colors: [
                    colors.accent.withValues(alpha: 0.22),
                    colors.bgCard,
                    colors.accentSoft.withValues(alpha: 0.18),
                  ],
                ),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 32,
                    backgroundColor: colors.accent,
                    child: const Text(
                      '梅',
                      style: TextStyle(color: Colors.white, fontSize: 24),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '我的',
                    style: TextStyle(
                      fontSize: 14,
                      color: colors.textSecondary,
                    ),
                  ),
                  Text(
                    '游客',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: .w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    summary,
                    style: TextStyle(color: colors.textSecondary, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
          if (latest != null) ...[
            const SizedBox(height: 16),
            _ContinueCard(
              item: latest,
              onOpen: () => widget.onOpenMovie(latest.id),
              onOpenHistory: widget.onOpenHistory,
            ),
          ],
          const SizedBox(height: 16),
          // 主打入口：放在最前面，用圆底图标 + 标签 + 关键词高亮突出。
          _EntryTile(
            icon: Icons.tv_rounded,
            title: '看电视',
            badge: '直播',
            subtitle: '央视、卫视、地方台，免费直播',
            highlights: const ['央视', '卫视'],
            featured: true,
            onTap: widget.onOpenLiveTv,
          ),
          const SizedBox(height: 6),
          const _ThemePicker(),
          const SizedBox(height: 16),
          _EntryTile(
            icon: Icons.play_circle_outline,
            title: '播放设置',
            subtitle: '硬件加速等播放选项',
            onTap: widget.onOpenPlayerSettings,
          ),
          _EntryTile(
            icon: Icons.favorite_border,
            title: '我的收藏',
            subtitle: _favorites.isEmpty
                ? '还没有收藏，去挑一部喜欢的片'
                : '最近收藏：${_favorites.first.title}',
            covers: _favorites.take(3).map((e) => e.coverUrl).toList(),
            onTap: widget.onOpenFavorites,
          ),
          if (_favorites.isNotEmpty) ...[
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '收藏预览',
                    style: TextStyle(
                      fontWeight: .w700,
                      fontSize: 16,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: widget.onOpenFavorites,
                  child: const Text('全部'),
                ),
              ],
            ),
            Builder(
              builder: (context) {
                final metrics = AdaptiveScope.of(context);
                final itemW = metrics.posterRailItemWidth;
                final railH =
                    metrics.posterRailHeight(itemWidth: itemW, metaHeight: 40);
                return SizedBox(
                  height: railH,
                  child: ListView.separated(
                    scrollDirection: .horizontal,
                    itemCount: _favorites.length,
                    separatorBuilder: (_, __) =>
                        SizedBox(width: metrics.railGap + 1),
                    itemBuilder: (context, i) {
                      final m = _favorites[i];
                      return MovieCard(
                        movie: m,
                        width: itemW,
                        onTap: () => widget.onOpenMovie(m.id),
                      );
                    },
                  ),
                );
              },
            ),
          ],
          ],
        ),
      ),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    required this.item,
    required this.onOpen,
    required this.onOpenHistory,
  });

  final HistoryItem item;
  final VoidCallback onOpen;
  final VoidCallback onOpenHistory;

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    final pct = item.duration > 0
        ? (item.progress / item.duration).clamp(0.0, 1.0)
        : 0.0;
    return Material(
      color: colors.bgCard,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onOpen,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '继续观看',
                      style: TextStyle(
                        fontWeight: .w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: onOpenHistory,
                    child: const Text('观看记录 ›'),
                  ),
                ],
              ),
              Row(
                children: [
                  SizedBox(
                    width: 56,
                    height: 80,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: PosterImage(url: item.coverUrl),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: TextStyle(
                            fontWeight: .w700,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.episodeName,
                          style: TextStyle(color: colors.textSecondary),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            _chip(
                              item.duration > 0
                                  ? '已看 ${(pct * 100).round()}%'
                                  : '可续播',
                              colors,
                            ),
                            const SizedBox(width: 6),
                            _chip('可续播', colors, ghost: true),
                          ],
                        ),
                        if (item.duration > 0) ...[
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: pct,
                              minHeight: 4,
                              backgroundColor: colors.border,
                              color: colors.accent,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(String text, MeimeiPalette colors, {bool ghost = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: ghost ? colors.bgSecondary : colors.accent.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          color: ghost ? colors.textSecondary : colors.accent,
          fontWeight: .w600,
        ),
      ),
    );
  }
}

class _ThemePicker extends StatelessWidget {
  const _ThemePicker();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<ThemeStore>();
    final colors = MeimeiPalette.of(context);
    return Column(
      crossAxisAlignment: .start,
      children: [
        Text(
          '主题',
          style: TextStyle(
            fontWeight: .w700,
            fontSize: 16,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final item in MeimeiPalette.all)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () => store.select(item.id),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        color: item.bgPrimary,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: store.id == item.id ? item.accent : colors.border,
                          width: store.id == item.id ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          Container(
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                              color: item.accent,
                              shape: .circle,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            item.name,
                            style: TextStyle(
                              fontSize: 11,
                              color: item.textPrimary,
                              fontWeight: store.id == item.id ? .w700 : .w400,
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
      ],
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.covers = const [],
    this.badge,
    this.highlights = const [],
    this.featured = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final List<String?> covers;

  /// Small pill after the title, e.g. 「直播」.
  final String? badge;

  /// Keywords in [subtitle] shown in the accent colour, bold.
  final List<String> highlights;

  /// Main entry: solid round icon, tinted card, bolder title.
  final bool featured;

  Widget _subtitle(MeimeiPalette colors) {
    if (highlights.isEmpty) {
      return Text(subtitle, maxLines: 1, overflow: .ellipsis);
    }
    final accentText = colors.brightness == Brightness.dark
        ? colors.accent
        : Color.lerp(colors.accent, Colors.black, 0.3)!;
    final pattern = RegExp(highlights.map(RegExp.escape).join('|'));
    final spans = <TextSpan>[];
    var cursor = 0;
    for (final m in pattern.allMatches(subtitle)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: subtitle.substring(cursor, m.start)));
      }
      spans.add(
        TextSpan(
          text: m.group(0),
          style: TextStyle(color: accentText, fontWeight: .w700),
        ),
      );
      cursor = m.end;
    }
    if (cursor < subtitle.length) {
      spans.add(TextSpan(text: subtitle.substring(cursor)));
    }
    return Text.rich(TextSpan(children: spans), maxLines: 1, overflow: .ellipsis);
  }

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    final badgeColor = Color.lerp(colors.accent, Colors.black, 0.12)!;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: featured
          ? Color.alphaBlend(colors.accent.withValues(alpha: 0.07), colors.bgCard)
          : null,
      shape: featured
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: colors.accent.withValues(alpha: 0.4)),
            )
          : null,
      child: ListTile(
        leading: featured
            ? CircleAvatar(
                radius: 20,
                backgroundColor: colors.accent,
                child: Icon(icon, color: Colors.white, size: 22),
              )
            : Icon(icon, color: colors.accent),
        title: Row(
          children: [
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: .ellipsis,
                style: TextStyle(fontWeight: featured ? .w700 : .w600),
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                decoration: BoxDecoration(
                  color: badgeColor,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badge!,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    height: 1.3,
                    fontWeight: .w700,
                  ),
                ),
              ),
            ],
          ],
        ),
        subtitle: _subtitle(colors),
        trailing: Row(
          mainAxisSize: .min,
          children: [
            if (covers.isNotEmpty)
              SizedBox(
                width: 54,
                height: 28,
                child: Stack(
                  children: [
                    for (var i = 0; i < covers.length && i < 3; i++)
                      Positioned(
                        left: i * 12.0,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: SizedBox(
                            width: 22,
                            height: 28,
                            child: PosterImage(url: covers[i]),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            const Icon(Icons.chevron_right),
          ],
        ),
        onTap: onTap,
      ),
    );
  }
}
