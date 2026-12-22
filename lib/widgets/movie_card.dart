import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../core/adaptive/adaptive_scope.dart';
import '../core/adaptive/focus_helpers.dart';
import '../core/adaptive/form_factor.dart';
import '../core/theme/meimei_palette.dart';
import '../data/models/movie_models.dart';
import 'default_poster.dart';

class MovieCard extends StatelessWidget {
  const MovieCard({
    super.key,
    required this.movie,
    required this.onTap,
    this.width,
    this.showRank = false,
    this.rankOverride,
    this.showUpdateBadge = false,
    this.editing = false,
    this.onRemove,
  });

  final Movie movie;
  final VoidCallback onTap;
  final double? width;
  final bool showRank;
  final int? rankOverride;
  final bool showUpdateBadge;
  final bool editing;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final metrics = AdaptiveScope.of(context);
    final colors = MeimeiPalette.of(context);
    final score = movie.displayScore;
    final rank = rankOverride ?? movie.rank;
    final subtitle = (movie.remarks ?? movie.subTitle ?? '').trim();

    final titleStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: colors.textPrimary,
          fontWeight: .w600,
          fontSize: 13 * metrics.densityScale,
          height: 1.2,
        );
    final subStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: colors.textTertiary,
          fontSize: 11 * metrics.densityScale,
          height: 1.2,
        );

    final textBlock = Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        const SizedBox(height: 6),
        Text(
          movie.title,
          maxLines: 1,
          overflow: .ellipsis,
          style: titleStyle,
        ),
        if (subtitle.isNotEmpty)
          Text(
            subtitle,
            maxLines: 1,
            overflow: .ellipsis,
            style: subStyle,
          ),
      ],
    );

    // Bounded height (GridView): poster flexes, text fixed → no 13px overflow.
    // Unbounded (horizontal rail + width): keep 2:3 poster.
    final card = LayoutBuilder(
      builder: (context, constraints) {
        final hasBoundedHeight =
            constraints.hasBoundedHeight && constraints.maxHeight < 10000;
        if (hasBoundedHeight) {
          return Column(
            crossAxisAlignment: .start,
            children: [
              Expanded(child: _posterFill(colors, score, rank)),
              textBlock,
            ],
          );
        }
        return Column(
          crossAxisAlignment: .start,
          mainAxisSize: .min,
          children: [
            AspectRatio(
              aspectRatio: 2 / 3,
              child: _posterFill(colors, score, rank),
            ),
            textBlock,
          ],
        );
      },
    );

    final child = width != null ? SizedBox(width: width, child: card) : card;

    if (metrics.formFactor.needsDirectionalFocus) {
      return FocusableTile(onTap: onTap, child: child);
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: child,
    );
  }

  Widget _posterFill(MeimeiPalette colors, double? score, int? rank) {
    final url = movie.coverUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Stack(
        fit: .expand,
        children: [
          Positioned.fill(
            child: url == null || url.isEmpty
                ? const DefaultPoster()
                : CachedNetworkImage(
                    imageUrl: url,
                    fit: .cover,
                    placeholder: (_, __) => const DefaultPoster(),
                    errorWidget: (_, __, ___) => const DefaultPoster(),
                  ),
          ),
          if (showRank && rank != null)
            Positioned(
              left: 6,
              top: 6,
              child: _badge(
                '#$rank',
                rank <= 3 ? colors.accent : colors.textPrimary,
              ),
            ),
          if (score != null)
            Positioned(
              right: 6,
              top: 6,
              child: _badge(score.toStringAsFixed(1), colors.accent),
            ),
          if (movie.latestEpisode != null && movie.latestEpisode! > 0)
            Positioned(
              left: 6,
              bottom: 6,
              child: _badge(
                movie.isEnd
                    ? '全${movie.latestEpisode}集'
                    : '更新至${movie.latestEpisode}集',
                Colors.black54,
              ),
            ),
          if (showUpdateBadge)
            Positioned(
              right: 6,
              bottom: 6,
              child: _badge('更新', const Color(0xFFE57373)),
            ),
          if (editing)
            Positioned(
              right: 4,
              top: 4,
              child: Material(
                color: colors.error,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onRemove,
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.close, size: 16, color: Colors.white),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _badge(String text, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: .w700,
        ),
      ),
    );
  }
}
