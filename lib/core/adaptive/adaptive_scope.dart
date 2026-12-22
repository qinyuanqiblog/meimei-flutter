import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'form_factor.dart';
import 'breakpoints.dart';

/// Force TV mode: `flutter run --dart-define=LEANBACK=true`
const bool kLeanbackDefine = bool.fromEnvironment('LEANBACK', defaultValue: false);

/// Provides [AdaptiveMetrics] down the tree. Place just under [MaterialApp].
class AdaptiveScope extends StatelessWidget {
  const AdaptiveScope({
    super.key,
    required this.child,
    this.leanbackOverride,
  });

  final Widget child;

  /// Force TV mode for debugging (`flutter run --dart-define=LEANBACK=true`).
  final bool? leanbackOverride;

  static AdaptiveMetrics of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<_AdaptiveInherited>();
    assert(scope != null, 'AdaptiveScope not found in context');
    return scope!.metrics;
  }

  static AdaptiveMetrics? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_AdaptiveInherited>()
        ?.metrics;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final mq = MediaQuery.of(context);
        final size = Size(
          constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : mq.size.width,
          constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : mq.size.height,
        );
        final orientation = size.width >= size.height
            ? Orientation.landscape
            : Orientation.portrait;

        final leanback = leanbackOverride ?? kLeanbackDefine;

        final formFactor = resolveFormFactor(
          size: size,
          orientation: orientation,
          platform: defaultTargetPlatform,
          leanback: leanback,
        );

        final metrics = AdaptiveMetrics(
          formFactor: formFactor,
          sizeClass: windowSizeClassForWidth(size.width),
          orientation: orientation,
          size: size,
          leanback: leanback || formFactor == AppFormFactor.tv,
        );

        // TV: bump text ~15% for 10-foot viewing; respect user accessibility scale.
        final MediaQueryData data;
        if (metrics.formFactor == AppFormFactor.tv) {
          final userFactor = mq.textScaler.scale(14) / 14;
          data = mq.copyWith(textScaler: TextScaler.linear(userFactor * 1.15));
        } else {
          data = mq;
        }

        return MediaQuery(
          data: data,
          child: _AdaptiveInherited(
            metrics: metrics,
            child: child,
          ),
        );
      },
    );
  }
}

class _AdaptiveInherited extends InheritedWidget {
  const _AdaptiveInherited({
    required this.metrics,
    required super.child,
  });

  final AdaptiveMetrics metrics;

  @override
  bool updateShouldNotify(_AdaptiveInherited oldWidget) {
    return metrics.formFactor != oldWidget.metrics.formFactor ||
        metrics.sizeClass != oldWidget.metrics.sizeClass ||
        metrics.orientation != oldWidget.metrics.orientation ||
        metrics.size != oldWidget.metrics.size ||
        metrics.leanback != oldWidget.metrics.leanback;
  }
}
