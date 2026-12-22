import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import 'default_poster.dart';

class PosterImage extends StatelessWidget {
  const PosterImage({
    super.key,
    this.url,
    this.aspectRatio = 2 / 3,
    this.borderRadius = 10,
  });

  final String? url;
  final double aspectRatio;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: url == null || url!.isEmpty
            ? const DefaultPoster()
            : CachedNetworkImage(
                imageUrl: url!,
                fit: .cover,
                placeholder: (_, __) => const DefaultPoster(),
                errorWidget: (_, __, ___) => const DefaultPoster(),
              ),
      ),
    );
  }
}
