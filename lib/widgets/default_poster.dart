import 'package:material_ui/material_ui.dart';

/// Branded fallback when a poster/cover URL is missing or fails to load.
class DefaultPoster extends StatelessWidget {
  const DefaultPoster({super.key});

  static const assetPath = 'assets/images/poster-default.png';

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      assetPath,
      fit: .cover,
      width: double.infinity,
      height: double.infinity,
      gaplessPlayback: true,
    );
  }
}
