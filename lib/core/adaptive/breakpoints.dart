/// Layout breakpoints (logical pixels), shared across phone / tablet / TV / desktop.
///
/// Inspired by Material window-size classes, tuned for 影视 grid density.
abstract final class Breakpoints {
  /// Compact phone portrait (~<600).
  static const double compact = 600;

  /// Medium tablet / large phone landscape.
  static const double medium = 840;

  /// Expanded tablet landscape / small TV / desktop.
  static const double expanded = 1200;

  /// Large TV / wide desktop — denser grids, side panels.
  static const double large = 1600;
}

enum WindowSizeClass {
  compact,
  medium,
  expanded,
  large,
}

WindowSizeClass windowSizeClassForWidth(double width) {
  if (width >= Breakpoints.large) return WindowSizeClass.large;
  if (width >= Breakpoints.expanded) return WindowSizeClass.expanded;
  if (width >= Breakpoints.medium) return WindowSizeClass.medium;
  return WindowSizeClass.compact;
}
