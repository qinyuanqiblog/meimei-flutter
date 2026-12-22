import 'package:material_ui/material_ui.dart';

import '../core/adaptive/adaptive_scope.dart';
import '../core/adaptive/form_factor.dart';
import '../core/theme/meimei_palette.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Shimmer
//
// 一个 [Shimmer] 持有一个动画；骨架里的每个大区域用一个 [ShimmerMask] 包起来，
// 整块区域共用同一道高光（同步扫过），而不是每个骨架块各自单独闪。
// 骨架块 [SkeletonBone] 只是纯色块，不再各自带 ShaderMask（省 saveLayer）。
// ─────────────────────────────────────────────────────────────────────────────

/// Shared shimmer clock for a skeleton subtree.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});

  final Widget child;

  static Animation<double>? of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_ShimmerScope>()?.animation;
  }

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _ShimmerScope(
      animation: _controller,
      child: widget.child,
    );
  }
}

class _ShimmerScope extends InheritedWidget {
  const _ShimmerScope({
    required this.animation,
    required super.child,
  });

  final Animation<double> animation;

  @override
  bool updateShouldNotify(_ShimmerScope oldWidget) =>
      animation != oldWidget.animation;
}

/// Sweeps one soft highlight across the whole [child] (only where it paints).
class ShimmerMask extends StatelessWidget {
  const ShimmerMask({super.key, required this.child, this.alpha});

  final Widget child;

  /// Peak opacity of the white highlight. Defaults by theme brightness.
  final double? alpha;

  @override
  Widget build(BuildContext context) {
    final animation = Shimmer.of(context);
    if (animation == null) return child;

    final dark = MeimeiPalette.of(context).brightness == Brightness.dark;
    final peak = alpha ?? (dark ? 0.10 : 0.60);
    final hi = Colors.white.withValues(alpha: peak);
    final lo = Colors.white.withValues(alpha: 0);

    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) {
            final dx = -1.7 + 3.4 * animation.value;
            return LinearGradient(
              begin: Alignment(dx - 0.7, -0.3),
              end: Alignment(dx + 0.7, 0.3),
              colors: [lo, hi, lo],
            ).createShader(bounds);
          },
          child: child,
        );
      },
    );
  }
}

/// Plain rounded block. Wrap a region with [ShimmerMask] to animate it.
class SkeletonBone extends StatelessWidget {
  const SkeletonBone({
    super.key,
    this.width,
    this.height,
    this.borderRadius = 8,
    this.color,
  });

  final double? width;
  final double? height;
  final double borderRadius;
  final Color? color;

  /// Visible-but-quiet block colour derived from the page background,
  /// so it works on any theme (bgSecondary was nearly invisible on bgPrimary).
  static Color baseOf(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    return colors.brightness == Brightness.dark
        ? Color.lerp(colors.bgPrimary, Colors.white, 0.09)!
        : Color.lerp(colors.bgPrimary, Colors.black, 0.075)!;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color ?? baseOf(context),
          borderRadius: BorderRadius.circular(borderRadius),
        ),
      ),
    );
  }
}

/// Bone on the hard-coded cream cards (drama card / play module).
const _creamBone = Color(0xFFE8DCCB);

// ─────────────────────────────────────────────────────────────────────────────
// Home
// ─────────────────────────────────────────────────────────────────────────────

/// Home loading layout — mirrors the real page: banner, 高分剧集, 经典电影,
/// 经典栏目, 二次元. Sizes come from the same [AdaptiveMetrics] values so the
/// swap to real content does not jump.
class HomePageSkeleton extends StatelessWidget {
  const HomePageSkeleton({super.key, this.showContinue = false});

  /// 本地有观看历史时，真实首页最上面会多一行「继续观看」，骨架也画一行。
  final bool showContinue;

  static const _sheetOverlap = 24.0;
  static const _sheetRadius = 20.0;

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    final metrics = AdaptiveScope.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final bannerH = metrics.bannerHeightForWidth(width);
    final pad = metrics.pagePadding;

    return Shimmer(
      child: ColoredBox(
        color: const Color(0xFF2D2320),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: bannerH - _sheetOverlap,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: bannerH,
                          child: const _BannerSkeleton(sheetOverlap: _sheetOverlap),
                        ),
                      ],
                    ),
                  ),
                  Material(
                    color: colors.bgPrimary,
                    elevation: 0,
                    shadowColor: Colors.transparent,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(_sheetRadius),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ShimmerMask(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (showContinue)
                            _HomeSection(
                              pad: pad,
                              child: const _ContinueRailSkeleton(),
                            ),
                          _HomeSection(pad: pad, child: const _DramaSkeleton()),
                          _HomeSection(pad: pad, child: const _ClassicRailSkeleton()),
                          _HomeSection(pad: pad, child: const _ColumnRailSkeleton()),
                          _HomeSection(pad: pad, child: const _AnimeGridSkeleton()),
                          const SizedBox(height: 28),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeSection extends StatelessWidget {
  const _HomeSection({required this.pad, required this.child});

  final double pad;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Same as the real home `_Section`: fromLTRB(pad, 18, pad, 0).
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 18, pad, 0),
      child: child,
    );
  }
}

class _BannerSkeleton extends StatelessWidget {
  const _BannerSkeleton({required this.sheetOverlap});

  final double sheetOverlap;

  @override
  Widget build(BuildContext context) {
    const bone = Color(0xFF4F403A);
    return ShimmerMask(
      alpha: 0.10,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF3A2E29), Color(0xFF2D2320)],
          ),
        ),
        child: Stack(
          children: [
            // Same anchor as the real banner copy (bottom: 44, left/right: 18).
            const Positioned(
              left: 18,
              right: 18,
              bottom: 44,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBone(width: 190, height: 26, borderRadius: 6, color: bone),
                  SizedBox(height: 5),
                  SkeletonBone(width: 250, height: 14, borderRadius: 4, color: bone),
                  SizedBox(height: 11),
                  SkeletonBone(
                    width: 104,
                    height: 30,
                    borderRadius: 999,
                    color: Color(0xFF5E4A42),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: sheetOverlap + 10,
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _Dot(active: true),
                  _Dot(),
                  _Dot(),
                  _Dot(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({this.active = false});

  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 6,
      height: 6,
      margin: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? const Color(0xFF8A6F63) : const Color(0xFF5E4A42),
      ),
    );
  }
}

class _SkeletonSectionHeader extends StatelessWidget {
  const _SkeletonSectionHeader();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(bottom: 11),
      child: SizedBox(
        height: 20,
        child: Row(
          children: [
            SkeletonBone(width: 88, height: 17, borderRadius: 4),
            Spacer(),
            SkeletonBone(width: 34, height: 12, borderRadius: 4),
          ],
        ),
      ),
    );
  }
}

class _DramaSkeleton extends StatelessWidget {
  const _DramaSkeleton();

  @override
  Widget build(BuildContext context) {
    final metrics = AdaptiveScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SkeletonSectionHeader(),
        for (var i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(height: 7),
          _DramaCardSkeleton(
            posterW: metrics.dramaPosterWidth,
            posterH: metrics.dramaPosterHeight,
            gap: metrics.railGap,
          ),
        ],
      ],
    );
  }
}

class _DramaCardSkeleton extends StatelessWidget {
  const _DramaCardSkeleton({
    required this.posterW,
    required this.posterH,
    required this.gap,
  });

  final double posterW;
  final double posterH;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(7, 6, 7, 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F0E6),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: const Color(0xB3E8DCD0)),
      ),
      child: Row(
        children: [
          SkeletonBone(
            width: posterW,
            height: posterH,
            borderRadius: 6,
            color: _creamBone,
          ),
          SizedBox(width: gap),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SkeletonBone(width: 150, height: 15, borderRadius: 4, color: _creamBone),
                SizedBox(height: 7),
                SkeletonBone(width: 84, height: 11, borderRadius: 4, color: _creamBone),
                SizedBox(height: 7),
                Row(
                  children: [
                    SkeletonBone(width: 36, height: 14, borderRadius: 999, color: _creamBone),
                    SizedBox(width: 4),
                    SkeletonBone(width: 36, height: 14, borderRadius: 999, color: _creamBone),
                  ],
                ),
                SizedBox(height: 7),
                SkeletonBone(
                  width: double.infinity,
                  height: 10,
                  borderRadius: 4,
                  color: _creamBone,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 继续观看：100×150 海报 + 标题 + 集数，和真实 `_ContinueSection` 同尺寸。
class _ContinueRailSkeleton extends StatelessWidget {
  const _ContinueRailSkeleton();

  @override
  Widget build(BuildContext context) {
    final metrics = AdaptiveScope.of(context);
    final itemW = metrics.posterRailItemWidth;
    final railH = metrics.posterRailHeight(itemWidth: itemW, metaHeight: 30);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SkeletonSectionHeader(),
        SizedBox(
          height: railH,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 6,
            separatorBuilder: (_, _) => SizedBox(width: metrics.railGap),
            itemBuilder: (_, _) => SizedBox(
              width: itemW,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Expanded(child: SkeletonBone(borderRadius: 8)),
                  const SizedBox(height: 6),
                  SkeletonBone(width: itemW * 0.8, height: 12, borderRadius: 4),
                  const SizedBox(height: 2),
                  SkeletonBone(width: itemW * 0.45, height: 10, borderRadius: 4),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ClassicRailSkeleton extends StatelessWidget {
  const _ClassicRailSkeleton();

  @override
  Widget build(BuildContext context) {
    final metrics = AdaptiveScope.of(context);
    final itemW = metrics.classicRailItemWidth;
    final railH = metrics.posterRailHeight(itemWidth: itemW, metaHeight: 32);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SkeletonSectionHeader(),
        SizedBox(
          height: railH,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 6,
            separatorBuilder: (_, _) => SizedBox(width: metrics.railGap + 1),
            itemBuilder: (_, _) => SizedBox(
              width: itemW,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Expanded(child: SkeletonBone(borderRadius: 10)),
                  const SizedBox(height: 7),
                  SkeletonBone(width: itemW * 0.8, height: 13, borderRadius: 4),
                  const SizedBox(height: 3),
                  const SkeletonBone(width: 34, height: 12, borderRadius: 4),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ColumnRailSkeleton extends StatelessWidget {
  const _ColumnRailSkeleton();

  @override
  Widget build(BuildContext context) {
    final metrics = AdaptiveScope.of(context);
    final cardW = metrics.columnCardWidth;
    final cardH = metrics.columnCardHeight;
    final inner = Colors.white.withValues(alpha: 0.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SkeletonSectionHeader(),
        SizedBox(
          height: cardH,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 4,
            separatorBuilder: (_, _) => SizedBox(width: metrics.railGap),
            itemBuilder: (_, _) => SizedBox(
              width: cardW,
              height: cardH,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const SkeletonBone(borderRadius: 9),
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 9,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SkeletonBone(width: 28, height: 9, borderRadius: 3, color: inner),
                        const SizedBox(height: 4),
                        SkeletonBone(width: cardW * 0.6, height: 14, borderRadius: 4, color: inner),
                        const SizedBox(height: 4),
                        SkeletonBone(width: cardW * 0.8, height: 10, borderRadius: 3, color: inner),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AnimeGridSkeleton extends StatelessWidget {
  const _AnimeGridSkeleton();

  @override
  Widget build(BuildContext context) {
    final metrics = AdaptiveScope.of(context);
    final pad = metrics.pagePadding;
    final cols = metrics.homeAnimeColumns;
    final gap = metrics.formFactor == AppFormFactor.phone ? 14.0 : 16.0;
    final contentW = metrics.contentMaxWidth ?? metrics.size.width;
    final itemW = (contentW - pad * 2 - gap * (cols - 1)) / cols;
    // Same maths as the real grid: 3:4 poster + fixed 42 meta.
    final itemH = itemW * 4 / 3 + 42;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SkeletonSectionHeader(),
        GridView.builder(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 6,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: gap,
            crossAxisSpacing: gap,
            mainAxisExtent: itemH,
          ),
          itemBuilder: (_, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Expanded(child: SkeletonBone(borderRadius: 11)),
              const SizedBox(height: 7),
              SkeletonBone(width: itemW * 0.8, height: 13, borderRadius: 4),
              const SizedBox(height: 3),
              const SkeletonBone(width: 30, height: 12, borderRadius: 4),
            ],
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Movie detail
// ─────────────────────────────────────────────────────────────────────────────

/// Movie detail loading layout — mirrors the real page: player dock (same
/// height rule as the player), title/score, meta line, 选集 grid, 简介,
/// 演职员表, 相关推荐.
class MovieDetailSkeleton extends StatelessWidget {
  const MovieDetailSkeleton({super.key});

  /// Keep in sync with `_MeimeiPlayerState._inlinePlayerHeight`.
  double _playerHeight(BuildContext context) {
    final metrics = AdaptiveScope.of(context);
    final size = MediaQuery.sizeOf(context);
    if (!metrics.isLandscape) {
      if (metrics.formFactor == AppFormFactor.phone) {
        return size.width * 9 / 16 * 1.3;
      }
      return size.width * 9 / 16;
    }
    return size.height *
        (metrics.formFactor == AppFormFactor.tv ? 0.55 : 0.42);
  }

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    final metrics = AdaptiveScope.of(context);
    final pad = metrics.pagePadding;
    final split = metrics.useWidePlaybackLayout;
    final top = MediaQuery.paddingOf(context).top;

    final info = Expanded(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: ShimmerMask(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _DetailInfoSkeleton(),
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 8, pad, 0),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _DetailMetaSkeleton(),
                    _PlayModuleSkeleton(),
                    _DetailDescSkeleton(),
                    _DetailCastSkeleton(),
                    _DetailRelatedSkeleton(),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );

    Widget dockButton(IconData icon, {double size = 18}) {
      return Container(
        width: 28,
        height: 28,
        decoration: const BoxDecoration(
          color: Color(0x59000000),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: size, color: Colors.white),
      );
    }

    Widget playerDock({required bool fillsAvailable}) {
      final surface = ShimmerMask(
        alpha: 0.06,
        child: ColoredBox(
          color: const Color(0xFF1A1412),
          child: Center(
            child: SkeletonBone(
              width: 56,
              height: 56,
              borderRadius: 28,
              color: Color(0xFF2A2220),
            ),
          ),
        ),
      );

      return ColoredBox(
        color: Colors.black,
        child: Stack(
          fit: fillsAvailable ? StackFit.expand : StackFit.loose,
          children: [
            if (fillsAvailable)
              surface
            else
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(height: top),
                  SizedBox(
                    height: _playerHeight(context),
                    width: double.infinity,
                    child: surface,
                  ),
                ],
              ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                  child: Row(
                    children: [
                      Material(
                        color: const Color(0x59000000),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => Navigator.of(context).maybePop(),
                          child: const SizedBox(
                            width: 28,
                            height: 28,
                            child: Icon(
                              Icons.arrow_back_ios_new_rounded,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const Spacer(),
                      dockButton(Icons.cast_rounded),
                      const SizedBox(width: 6),
                      dockButton(Icons.favorite_border_rounded),
                      const SizedBox(width: 6),
                      dockButton(Icons.share_rounded),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    const fraudTip = ColoredBox(
      color: Color(0xFF1A1412),
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 5, 12, 6),
          child: Text(
            '本站免费观影，切勿轻信视频内广告、加群或转账信息',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xB8FFE8D6),
              fontSize: 10,
              height: 1.45,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );

    return Shimmer(
      child: split
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 7,
                  child: ColoredBox(
                    color: Colors.black,
                    child: SafeArea(
                      right: false,
                      child: Column(
                        children: [
                          Expanded(child: playerDock(fillsAvailable: true)),
                          fraudTip,
                        ],
                      ),
                    ),
                  ),
                ),
                VerticalDivider(width: 1, color: colors.border),
                Expanded(
                  flex: 5,
                  child: SafeArea(left: false, child: Column(children: [info])),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                playerDock(fillsAvailable: false),
                fraudTip,
                info,
              ],
            ),
    );
  }
}

/// 标题 / 副标题 / 评分行（对应 `_buildVideoInfo`）。
class _DetailInfoSkeleton extends StatelessWidget {
  const _DetailInfoSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBone(width: 220, height: 22, borderRadius: 6),
          SizedBox(height: 6),
          SkeletonBone(width: 150, height: 12, borderRadius: 4),
          SizedBox(height: 10),
          Row(
            children: [
              SkeletonBone(width: 12, height: 12, borderRadius: 6),
              SizedBox(width: 4),
              SkeletonBone(width: 28, height: 17, borderRadius: 4),
              SizedBox(width: 6),
              SkeletonBone(width: 52, height: 11, borderRadius: 4),
              Spacer(),
              SkeletonBone(width: 24, height: 12, borderRadius: 4),
            ],
          ),
        ],
      ),
    );
  }
}

/// 纯文字 meta 行（地区 › 类型 › 年份），不是胶囊。
class _DetailMetaSkeleton extends StatelessWidget {
  const _DetailMetaSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: SizedBox(
        height: 16,
        child: Row(
          children: [
            SkeletonBone(width: 34, height: 12, borderRadius: 4),
            SizedBox(width: 10),
            SkeletonBone(width: 30, height: 12, borderRadius: 4),
            SizedBox(width: 10),
            SkeletonBone(width: 38, height: 12, borderRadius: 4),
            SizedBox(width: 10),
            SkeletonBone(width: 30, height: 12, borderRadius: 4),
            SizedBox(width: 10),
            SkeletonBone(width: 56, height: 12, borderRadius: 4),
          ],
        ),
      ),
    );
  }
}

class _TitleBar extends StatelessWidget {
  const _TitleBar();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(right: 8),
      child: SkeletonBone(width: 4, height: 14, borderRadius: 2),
    );
  }
}

/// 选集卡片：5 列、1.85 比例的网格，与真实 `_buildEpisodeGrid` 同一套算法。
class _PlayModuleSkeleton extends StatelessWidget {
  const _PlayModuleSkeleton();

  static const _cols = 5;
  static const _gap = 6.0;
  static const _aspect = 1.85;
  static const _rows = 4;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F0E6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xD9E8DCD0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: SizedBox(
              height: 24,
              child: Row(
                children: [
                  _TitleBar(),
                  SkeletonBone(width: 32, height: 14, borderRadius: 4, color: _creamBone),
                  SizedBox(width: 6),
                  SkeletonBone(width: 28, height: 11, borderRadius: 4, color: _creamBone),
                  Spacer(),
                  SkeletonBone(width: 40, height: 22, borderRadius: 7, color: _creamBone),
                  SizedBox(width: 5),
                  SkeletonBone(width: 40, height: 22, borderRadius: 7, color: _creamBone),
                ],
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, c) {
              final itemW = (c.maxWidth - _gap * (_cols - 1)) / _cols;
              final itemH = itemW / _aspect;
              return SizedBox(
                width: double.infinity,
                height: _rows * itemH + (_rows - 1) * _gap,
                child: GridView.builder(
                  padding: EdgeInsets.zero,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _cols * _rows,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: _cols,
                    mainAxisSpacing: _gap,
                    crossAxisSpacing: _gap,
                    childAspectRatio: _aspect,
                  ),
                  itemBuilder: (_, _) =>
                      const SkeletonBone(borderRadius: 8, color: _creamBone),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _DetailSectionTitle extends StatelessWidget {
  const _DetailSectionTitle({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SizedBox(
        height: 17,
        child: Row(
          children: [
            const _TitleBar(),
            SkeletonBone(width: width, height: 14, borderRadius: 4),
          ],
        ),
      ),
    );
  }
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({required this.child, this.bottom = 16});

  final Widget child;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(bottom: bottom),
      padding: const EdgeInsets.only(top: 4),
      child: child,
    );
  }
}

class _DetailDescSkeleton extends StatelessWidget {
  const _DetailDescSkeleton();

  @override
  Widget build(BuildContext context) {
    return const _DetailSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DetailSectionTitle(width: 56),
          SkeletonBone(width: double.infinity, height: 13, borderRadius: 4),
          SizedBox(height: 8),
          SkeletonBone(width: double.infinity, height: 13, borderRadius: 4),
          SizedBox(height: 8),
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: 0.6,
            child: SkeletonBone(height: 13, borderRadius: 4),
          ),
          SizedBox(height: 8),
          SkeletonBone(width: 24, height: 11, borderRadius: 4),
        ],
      ),
    );
  }
}

class _DetailCastSkeleton extends StatelessWidget {
  const _DetailCastSkeleton();

  @override
  Widget build(BuildContext context) {
    return _DetailSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _DetailSectionTitle(width: 56),
          const SkeletonBone(width: 24, height: 11, borderRadius: 4),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (var i = 0; i < 6; i++)
                const SizedBox(
                  width: 48,
                  child: Column(
                    children: [
                      SkeletonBone(width: 40, height: 40, borderRadius: 20),
                      SizedBox(height: 4),
                      SkeletonBone(width: 36, height: 11, borderRadius: 4),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DetailRelatedSkeleton extends StatelessWidget {
  const _DetailRelatedSkeleton();

  @override
  Widget build(BuildContext context) {
    return _DetailSection(
      bottom: 4,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _DetailSectionTitle(width: 56),
          GridView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 6,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 0.58,
            ),
            itemBuilder: (_, _) => const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: SkeletonBone(borderRadius: 8)),
                SizedBox(height: 6),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: 0.8,
                  child: SkeletonBone(height: 12, borderRadius: 4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
