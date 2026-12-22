import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Bilibili-style 2D image thumb for the player scrubber.
class PlayerThumbShape extends SliderComponentShape {
  const PlayerThumbShape({
    required this.image,
    this.size = 22,
  });

  final ui.Image image;
  final double size;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => Size(size, size);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final scale = 1.0 + (activationAnimation.value * 0.12);
    final drawSize = size * scale;
    final dst = Rect.fromCenter(
      center: center,
      width: drawSize,
      height: drawSize,
    );
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    canvas.drawImageRect(
      image,
      src,
      dst,
      Paint()..filterQuality = FilterQuality.high,
    );
  }
}
