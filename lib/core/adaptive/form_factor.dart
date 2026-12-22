import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'breakpoints.dart';

/// Product form factor — drives nav chrome, focus policy, and density.
enum AppFormFactor {
  /// Handset; bottom tab bar in portrait.
  phone,

  /// iPad / Android tablet; NavigationRail.
  tablet,

  /// Android TV / leanback / living-room distance.
  tv,

  /// Windows / macOS / Linux / large web.
  desktop,
}

extension AppFormFactorX on AppFormFactor {
  bool get isLeanback => this == AppFormFactor.tv;

  /// Prefer D-pad / keyboard focus over fine pointer.
  bool get needsDirectionalFocus =>
      this == AppFormFactor.tv || this == AppFormFactor.desktop;

  /// Side navigation instead of bottom tabs.
  bool get useNavigationRail =>
      this == AppFormFactor.tablet ||
      this == AppFormFactor.tv ||
      this == AppFormFactor.desktop;
}

/// Resolves form factor from window metrics + platform.
///
/// [leanback] should be true when running under Android TV / Fire TV
/// (set via MethodChannel later; heuristic fallback when false).
AppFormFactor resolveFormFactor({
  required Size size,
  required Orientation orientation,
  required TargetPlatform platform,
  bool leanback = false,
}) {
  if (leanback) return AppFormFactor.tv;

  final isDesktopHost = !kIsWeb &&
      (platform == TargetPlatform.windows ||
          platform == TargetPlatform.linux ||
          platform == TargetPlatform.macOS);

  if (isDesktopHost) return AppFormFactor.desktop;

  // Web: treat wide viewports as desktop shell (aligns with meimei-client pc-nav).
  if (kIsWeb && size.width >= Breakpoints.expanded) {
    return AppFormFactor.desktop;
  }

  final shortest = size.shortestSide;
  final longest = size.longestSide;

  // Living-room heuristic: large landscape canvas (typical 1080p/4K TV).
  if (orientation == Orientation.landscape &&
      shortest >= 720 &&
      longest >= 1280) {
    return AppFormFactor.tv;
  }

  if (shortest >= Breakpoints.compact) return AppFormFactor.tablet;
  return AppFormFactor.phone;
}

/// Layout hints derived from form factor + orientation + window class.
@immutable
class AdaptiveMetrics {
  const AdaptiveMetrics({
    required this.formFactor,
    required this.sizeClass,
    required this.orientation,
    required this.size,
    required this.leanback,
  });

  final AppFormFactor formFactor;
  final WindowSizeClass sizeClass;
  final Orientation orientation;
  final Size size;
  final bool leanback;

  bool get isLandscape => orientation == Orientation.landscape;

  /// Phone in landscape still uses compact chrome, but player/detail can split.
  bool get phoneLandscape =>
      formFactor == AppFormFactor.phone && isLandscape;

  /// Tablet / TV / desktop landscape: player fills window with side content
  /// (Kazumi-style `fillsWindow` when width > height on non-phone).
  bool get useWidePlaybackLayout =>
      formFactor != AppFormFactor.phone && isLandscape;

  /// Poster grid column count for home / search / favorites.
  int get movieGridColumns {
    switch (formFactor) {
      case AppFormFactor.tv:
        return size.width >= Breakpoints.large ? 8 : 6;
      case AppFormFactor.desktop:
        if (sizeClass == WindowSizeClass.large) return 7;
        if (sizeClass == WindowSizeClass.expanded) return 6;
        return 5;
      case AppFormFactor.tablet:
        return isLandscape ? 5 : 4;
      case AppFormFactor.phone:
        return isLandscape ? 4 : 3;
    }
  }

  /// Horizontal list item width for "继续观看 / 收藏预览" rows.
  /// Phone portrait keeps H5 200rpx → 100.
  double get posterRailItemWidth {
    switch (formFactor) {
      case AppFormFactor.tv:
        return 160;
      case AppFormFactor.desktop:
        return 140;
      case AppFormFactor.tablet:
        return 120;
      case AppFormFactor.phone:
        return isLandscape ? 110 : 100;
    }
  }

  /// Classic / recommend poster rail (H5 phone: 240rpx → 120).
  double get classicRailItemWidth {
    switch (formFactor) {
      case AppFormFactor.tv:
        return 180;
      case AppFormFactor.desktop:
        return 160;
      case AppFormFactor.tablet:
        return 140;
      case AppFormFactor.phone:
        return isLandscape ? 130 : 120;
    }
  }

  /// Home column cards (H5 phone: 280×220rpx → 140×110).
  double get columnCardWidth {
    switch (formFactor) {
      case AppFormFactor.tv:
        return 220;
      case AppFormFactor.desktop:
        return 200;
      case AppFormFactor.tablet:
        return 170;
      case AppFormFactor.phone:
        return isLandscape ? 150 : 140;
    }
  }

  double get columnCardHeight => columnCardWidth * (110 / 140);

  /// Drama list thumb (H5 phone: 118×158rpx → 59×79).
  double get dramaPosterWidth {
    switch (formFactor) {
      case AppFormFactor.tv:
        return 84;
      case AppFormFactor.desktop:
        return 76;
      case AppFormFactor.tablet:
        return 70;
      case AppFormFactor.phone:
        return isLandscape ? 64 : 59;
    }
  }

  double get dramaPosterHeight => dramaPosterWidth * (79 / 59);

  /// Search "猜你喜欢" rail (H5 phone: 160rpx → 80).
  double get searchGuessRailWidth {
    switch (formFactor) {
      case AppFormFactor.tv:
        return 120;
      case AppFormFactor.desktop:
        return 110;
      case AppFormFactor.tablet:
        return 96;
      case AppFormFactor.phone:
        return isLandscape ? 88 : 80;
    }
  }

  /// Home 二次元 grid columns (phone stays 2 like H5).
  int get homeAnimeColumns {
    switch (formFactor) {
      case AppFormFactor.tv:
        return size.width >= Breakpoints.large ? 5 : 4;
      case AppFormFactor.desktop:
        return sizeClass == WindowSizeClass.large ? 5 : 4;
      case AppFormFactor.tablet:
        return isLandscape ? 4 : 3;
      case AppFormFactor.phone:
        return 2;
    }
  }

  /// Page horizontal padding (phone matches H5 32rpx → 16).
  double get pagePadding {
    switch (formFactor) {
      case AppFormFactor.tv:
        return 28;
      case AppFormFactor.desktop:
        return 24;
      case AppFormFactor.tablet:
        return 20;
      case AppFormFactor.phone:
        return 16;
    }
  }

  /// Gap between horizontal rail cards.
  double get railGap {
    switch (formFactor) {
      case AppFormFactor.tv:
        return 14;
      case AppFormFactor.desktop:
        return 12;
      case AppFormFactor.tablet:
        return 10;
      case AppFormFactor.phone:
        return 9;
    }
  }

  /// Banner height from width; phone keeps H5 clamp, larger form factors open up.
  double bannerHeightForWidth(double width) {
    final raw = width * 620 / 750;
    switch (formFactor) {
      case AppFormFactor.tv:
        return raw.clamp(360.0, 560.0);
      case AppFormFactor.desktop:
        return raw.clamp(320.0, 480.0);
      case AppFormFactor.tablet:
        return raw.clamp(300.0, 420.0);
      case AppFormFactor.phone:
        return raw.clamp(260.0, 340.0);
    }
  }

  /// Vertical extent for a 2:3 poster rail + title/meta under it.
  double posterRailHeight({
    required double itemWidth,
    double metaHeight = 42,
  }) {
    return itemWidth * (3 / 2) + metaHeight;
  }

  /// Minimum touch / focus target (Material 48; TV larger for 10-foot UI).
  double get minInteractiveSize {
    switch (formFactor) {
      case AppFormFactor.tv:
        return 64;
      case AppFormFactor.desktop:
        return 44;
      case AppFormFactor.tablet:
      case AppFormFactor.phone:
        return 48;
    }
  }

  /// Content max width on very wide desktop (avoid stretched rows).
  double? get contentMaxWidth {
    if (formFactor == AppFormFactor.desktop &&
        size.width > Breakpoints.large) {
      return 1400;
    }
    return null;
  }

  /// Scale factor for body text / icons on TV (10-foot viewing).
  double get densityScale {
    switch (formFactor) {
      case AppFormFactor.tv:
        return 1.25;
      case AppFormFactor.desktop:
        return 1.05;
      case AppFormFactor.tablet:
        return 1.0;
      case AppFormFactor.phone:
        return 1.0;
    }
  }
}
