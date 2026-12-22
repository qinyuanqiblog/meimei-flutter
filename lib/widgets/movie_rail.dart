import 'package:material_ui/material_ui.dart';

import '../core/adaptive/adaptive_scope.dart';
import '../core/theme/meimei_colors.dart';
import '../data/models/movie_models.dart';
import 'movie_card.dart';

class MovieRail extends StatelessWidget {
  const MovieRail({
    super.key,
    required this.title,
    required this.movies,
    required this.onMovieTap,
    this.onMore,
    this.moreLabel = '更多',
  });

  final String title;
  final List<Movie> movies;
  final ValueChanged<Movie> onMovieTap;
  final VoidCallback? onMore;
  final String moreLabel;

  @override
  Widget build(BuildContext context) {
    if (movies.isEmpty) return const SizedBox.shrink();
    final metrics = AdaptiveScope.of(context);
    final itemW = metrics.posterRailItemWidth;

    return Column(
      crossAxisAlignment: .start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: MeimeiColors.textPrimary,
                        fontWeight: .w700,
                      ),
                ),
              ),
              if (onMore != null)
                TextButton(
                  onPressed: onMore,
                  child: Text(
                    moreLabel,
                    style: const TextStyle(color: MeimeiColors.textSecondary),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: itemW * 1.7 + 40,
          child: ListView.separated(
            scrollDirection: .horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: movies.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final m = movies[i];
              return MovieCard(
                movie: m,
                width: itemW,
                onTap: () => onMovieTap(m),
              );
            },
          ),
        ),
      ],
    );
  }
}
