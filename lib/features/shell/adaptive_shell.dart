import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/adaptive/adaptive_scope.dart';
import '../../core/adaptive/form_factor.dart';
import '../../core/theme/meimei_palette.dart';
import '../home/home_page.dart';
import '../me/me_page.dart';
import '../ranking/ranking_page.dart';

/// Top-level chrome: bottom tabs (phone) ↔ NavigationRail (tablet/TV/desktop).
class AdaptiveShell extends StatefulWidget {
  const AdaptiveShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  State<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends State<AdaptiveShell> {
  static const _destinations = <_ShellDest>[
    _ShellDest(label: '首页', icon: Icons.home_outlined, selectedIcon: Icons.home),
    _ShellDest(
      label: '排行',
      icon: Icons.leaderboard_outlined,
      selectedIcon: Icons.leaderboard,
    ),
    _ShellDest(
      label: '我的',
      icon: Icons.person_outline,
      selectedIcon: Icons.person,
    ),
  ];

  void _goBranch(int index) {
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final metrics = AdaptiveScope.of(context);
    final index = widget.navigationShell.currentIndex;

    if (metrics.formFactor.useNavigationRail) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: index,
              onDestinationSelected: _goBranch,
              extended: metrics.formFactor == AppFormFactor.desktop ||
                  metrics.formFactor == AppFormFactor.tv ||
                  metrics.size.width >= 900,
              labelType: (metrics.formFactor == AppFormFactor.desktop ||
                      metrics.formFactor == AppFormFactor.tv ||
                      metrics.size.width >= 900)
                  ? NavigationRailLabelType.none
                  : NavigationRailLabelType.all,
              leading: Padding(
                padding: EdgeInsets.only(
                  top: metrics.formFactor == AppFormFactor.tv ? 24 : 12,
                  bottom: 8,
                ),
                child: CircleAvatar(
                  radius: metrics.formFactor == AppFormFactor.tv ? 28 : 20,
                  backgroundColor: MeimeiPalette.of(context).accent,
                  child: Text(
                    '梅',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: metrics.formFactor == AppFormFactor.tv ? 22 : 16,
                      fontWeight: .bold,
                    ),
                  ),
                ),
              ),
              destinations: [
                for (final d in _destinations)
                  NavigationRailDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selectedIcon),
                    label: Text(d.label),
                  ),
              ],
            ),
            VerticalDivider(width: 1, color: MeimeiPalette.of(context).border),
            Expanded(child: widget.navigationShell),
          ],
        ),
      );
    }

    return Scaffold(
      body: widget.navigationShell,
      bottomNavigationBar: _CinemaTabBar(
        index: index,
        onSelected: _goBranch,
        compact: metrics.phoneLandscape,
      ),
    );
  }
}

class _ShellDest {
  const _ShellDest({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// Branch page wrappers used by go_router StatefulShellRoute.
class HomeBranch extends StatelessWidget {
  const HomeBranch({super.key});

  @override
  Widget build(BuildContext context) {
    return HomePage(
      onOpenSearch: () => context.push('/search'),
      onOpenMovie: (id) => context.push('/movie/$id'),
      onOpenTopicList: () => context.push('/topic'),
      onOpenTopic: (id) => context.push('/topic/$id'),
      onOpenHistory: () => context.push('/history'),
      onOpenRanking: () =>
          StatefulNavigationShell.of(context).goBranch(1),
    );
  }
}

class RankingBranch extends StatelessWidget {
  const RankingBranch({super.key});

  @override
  Widget build(BuildContext context) {
    return RankingPage(
      onOpenMovie: (id) => context.push('/movie/$id'),
      onOpenSearch: () => context.push('/search'),
    );
  }
}

class MeBranch extends StatelessWidget {
  const MeBranch({super.key});

  @override
  Widget build(BuildContext context) {
    return MePage(
      onOpenFavorites: () => context.push('/favorites'),
      onOpenHistory: () => context.push('/history'),
      onOpenMovie: (id) => context.push('/movie/$id'),
      onOpenPlayerSettings: () => context.push('/player-settings'),
      onOpenLiveTv: () => context.push('/live-tv'),
    );
  }
}

class _CinemaTabBar extends StatelessWidget {
  const _CinemaTabBar({
    required this.index,
    required this.onSelected,
    required this.compact,
  });

  final int index;
  final ValueChanged<int> onSelected;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    const items = [
      (Icons.home_outlined, Icons.home, '首页'),
      (Icons.leaderboard_outlined, Icons.leaderboard, '排行'),
      (Icons.person_outline, Icons.person, '我的'),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgPrimary,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: compact ? 52 : 58,
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: InkWell(
                    onTap: () => onSelected(i),
                    child: Column(
                      mainAxisAlignment: .center,
                      children: [
                        Icon(
                          index == i ? items[i].$2 : items[i].$1,
                          size: 22,
                          color: index == i ? colors.accent : colors.textSecondary,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          items[i].$3,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: index == i ? .w600 : .w400,
                            color: index == i ? colors.accent : colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

