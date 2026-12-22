import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/meimei_palette.dart';
import '../../data/iptv/iptv_health.dart';
import '../../data/iptv/iptv_models.dart';

/// Virtual categories shown on top of the real ones.
const kLiveFavoriteGroup = '我的收藏';
const kLiveRecentGroup = '最近看过';

bool isVirtualLiveGroup(String g) =>
    g == kLiveFavoriteGroup || g == kLiveRecentGroup;

/// Colours for the live-TV browser.
///
/// Everything comes from one warm family (cream → sand → peach → rose) so the
/// page no longer mixes yellow cream, muddy grey and cold pink. The accent is
/// only used for small marks (bars, icons); larger selected areas use a tint
/// that sits between the background and the accent.
@immutable
class LiveColors {
  const LiveColors._({
    required this.panel,
    required this.group,
    required this.groupSelected,
    required this.rowSelected,
    required this.marker,
    required this.markerText,
    required this.title,
    required this.sub,
    required this.tertiary,
    required this.divider,
    required this.placeholderBg,
    required this.placeholderIcon,
    required this.field,
  });

  /// Channel list background.
  final Color panel;

  /// Category column background.
  final Color group;

  /// Selected category background.
  final Color groupSelected;

  /// Selected (playing) channel row background.
  final Color rowSelected;

  /// Small accent marks: left bars, play icon, cursor.
  final Color marker;

  /// Accent used for text (deeper than [marker] so it stays readable).
  final Color markerText;

  final Color title;
  final Color sub;
  final Color tertiary;
  final Color divider;
  final Color placeholderBg;
  final Color placeholderIcon;

  /// Search field background.
  final Color field;

  /// “可用” dot.
  static const ok = Color(0xFF5BAA7C);

  /// [dark] is the fullscreen drawer / dark chrome; otherwise the page theme.
  factory LiveColors.of(BuildContext context, {required bool dark}) {
    final p = MeimeiPalette.of(context);

    if (dark) {
      const panel = Color(0xFF141414);
      return LiveColors._(
        panel: panel,
        group: const Color(0xFF1A1A1A),
        groupSelected: const Color(0xFF242424),
        rowSelected: Color.alphaBlend(p.accent.withValues(alpha: 0.18), panel),
        marker: p.accent,
        markerText: Color.lerp(p.accent, Colors.white, 0.2)!,
        title: Colors.white,
        sub: Colors.white54,
        tertiary: Colors.white38,
        divider: Colors.white12,
        placeholderBg: const Color(0xFF2A2A2A),
        placeholderIcon: Colors.white38,
        field: const Color(0xFF242424),
      );
    }

    // Dark app themes (暗夜流光): use the theme's own surfaces.
    if (p.brightness == Brightness.dark) {
      final selected = Color.alphaBlend(
        p.accent.withValues(alpha: 0.18),
        p.bgPrimary,
      );
      return LiveColors._(
        panel: p.bgPrimary,
        group: p.bgSecondary,
        groupSelected: selected,
        rowSelected: selected,
        marker: p.accent,
        markerText: p.accent,
        title: p.textPrimary,
        sub: p.textSecondary,
        tertiary: p.textTertiary,
        divider: p.border,
        placeholderBg: selected,
        placeholderIcon: p.accent,
        field: p.bgCard,
      );
    }

    // 清新暖阳: hand-tuned so cream / sand / peach / rose read as one family.
    if (p.id == MeimeiPalette.warmLight.id) {
      return const LiveColors._(
        panel: Color(0xFFFFFAF2),
        group: Color(0xFFEFE2CF),
        groupSelected: Color(0xFFFBE3D6),
        rowSelected: Color(0xFFFBE3D6),
        marker: Color(0xFFE88F9B),
        markerText: Color(0xFFB5535F),
        title: Color(0xFF2D2320),
        sub: Color(0xFF8B7355),
        tertiary: Color(0xFFA8927A),
        divider: Color(0xFFEFE3D3),
        placeholderBg: Color(0xFFFBE3D6),
        placeholderIcon: Color(0xFFD98A7A),
        field: Color(0xFFEFE2CF),
      );
    }

    // Other light themes: derive the same structure from the theme tokens.
    final panel = Color.lerp(p.bgPrimary, Colors.white, 0.6)!;
    final group = Color.alphaBlend(
      p.textSecondary.withValues(alpha: 0.10),
      p.bgPrimary,
    );
    final selected = Color.alphaBlend(p.accent.withValues(alpha: 0.16), panel);
    return LiveColors._(
      panel: panel,
      group: group,
      groupSelected: selected,
      rowSelected: selected,
      marker: p.accent,
      markerText: Color.lerp(p.accent, Colors.black, 0.3)!,
      title: p.textPrimary,
      sub: p.textSecondary,
      tertiary: Color.lerp(p.textTertiary, p.textSecondary, 0.35)!,
      divider: Color.alphaBlend(p.textSecondary.withValues(alpha: 0.15), panel),
      placeholderBg: selected,
      placeholderIcon: Color.lerp(p.accent, Colors.black, 0.1)!,
      field: group,
    );
  }
}

/// Channel logo with a TV-icon placeholder.
class LiveLogo extends StatelessWidget {
  const LiveLogo({super.key, this.url, this.dark = false, this.size = 40});

  final String? url;
  final bool dark;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = LiveColors.of(context, dark: dark);
    Widget placeholder() => ColoredBox(
      color: c.placeholderBg,
      child: Icon(Icons.tv, color: c.placeholderIcon, size: size * 0.5),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: size,
        height: size,
        child: url == null || url!.isEmpty
            ? placeholder()
            : CachedNetworkImage(
                imageUrl: url!,
                fit: BoxFit.cover,
                errorWidget: (context, url, error) => placeholder(),
              ),
      ),
    );
  }
}

/// One channel row: logo, name, “正在播放” / “暂无信号”, favourite star.
class LiveChannelTile extends StatelessWidget {
  const LiveChannelTile({
    super.key,
    required this.channel,
    required this.selected,
    required this.favorite,
    required this.status,
    required this.dark,
    required this.compact,
    required this.onTap,
    required this.onLongPress,
  });

  final IptvChannel channel;
  final bool selected;
  final bool favorite;
  final IptvChannelStatus status;
  final bool dark;
  final bool compact;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = LiveColors.of(context, dark: dark);

    final dead = status == IptvChannelStatus.dead;
    String? sub;
    Color subTone = c.sub;
    if (dead) {
      sub = '暂无信号';
      subTone = c.tertiary;
    } else if (selected) {
      sub = '正在播放';
      subTone = c.markerText;
    } else if (status == IptvChannelStatus.unknown) {
      // Not verified yet: say so instead of pretending it plays.
      sub = '检测中…';
      subTone = c.tertiary;
    }

    final showOkDot = status == IptvChannelStatus.ok && !selected;

    // The playing channel is a soft rounded card inset from the edges (no
    // hard left bar), so it never touches the category column's own marker
    // or scrollbar next to it.
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8, vertical: 1),
      child: Material(
        color: selected ? c.rowSelected : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected
                ? c.marker.withValues(alpha: 0.45)
                : Colors.transparent,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          dense: compact,
          contentPadding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 10,
            vertical: 0,
          ),
          leading: LiveLogo(
            url: channel.logoUrl,
            dark: dark,
            size: compact ? 36 : 40,
          ),
          title: Text(
            channel.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: dead && !selected
                  ? c.title.withValues(alpha: 0.45)
                  : c.title,
              fontSize: compact ? 13 : 14,
            ),
          ),
          subtitle: sub == null
              ? null
              : Text(sub, style: TextStyle(color: subTone, fontSize: 11)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showOkDot)
                Container(
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                    color: LiveColors.ok,
                    shape: BoxShape.circle,
                  ),
                ),
              if (showOkDot && favorite) const SizedBox(width: 8),
              if (selected)
                Icon(Icons.graphic_eq, color: c.markerText, size: 18),
              if (selected && favorite) const SizedBox(width: 6),
              if (favorite)
                const Icon(
                  Icons.star_rounded,
                  color: Color(0xFFFFB300),
                  size: 18,
                ),
            ],
          ),
          onTap: onTap,
          onLongPress: onLongPress,
        ),
      ),
    );
  }
}

/// Category + channel browser.
///
/// * [topTabs] false (side panel / fullscreen drawer): categories | channels.
/// * [topTabs] true (portrait phone): a horizontally scrolling category strip
///   on top and the channel list below, using the full width. There is no
///   vertical category scrollbar to collide with the channel list.
class LiveChannelBrowser extends StatelessWidget {
  const LiveChannelBrowser({
    super.key,
    required this.byGroup,
    required this.selectedGroup,
    required this.currentId,
    required this.favoriteIds,
    required this.statusOf,
    required this.dark,
    required this.compact,
    this.topTabs = false,
    required this.onGroupChanged,
    required this.onSelect,
    required this.onToggleFavorite,
  });

  final Map<String, List<IptvChannel>> byGroup;
  final String? selectedGroup;
  final String? currentId;
  final Set<String> favoriteIds;
  final IptvChannelStatus Function(IptvChannel) statusOf;
  final bool dark;
  final bool compact;
  final bool topTabs;
  final ValueChanged<String> onGroupChanged;
  final ValueChanged<IptvChannel> onSelect;
  final ValueChanged<IptvChannel> onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final c = LiveColors.of(context, dark: dark);
    final groups = byGroup.keys.toList(growable: false);
    if (groups.isEmpty) {
      return ColoredBox(
        color: c.panel,
        child: Center(
          child: Text('正在整理频道…', style: TextStyle(color: c.sub)),
        ),
      );
    }

    final group = (selectedGroup != null && byGroup.containsKey(selectedGroup))
        ? selectedGroup!
        : groups.first;
    final channels = byGroup[group] ?? const <IptvChannel>[];
    final groupW = compact ? 96.0 : 108.0;

    final list = ListView.builder(
      // New key per category: start from the top instead of keeping the
      // previous category's scroll offset.
      key: ValueKey(group),
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: channels.length,
      itemBuilder: (context, i) {
        final ch = channels[i];
        return LiveChannelTile(
          channel: ch,
          selected: ch.id == currentId,
          favorite: favoriteIds.contains(ch.id),
          status: statusOf(ch),
          dark: dark,
          compact: compact,
          onTap: () => onSelect(ch),
          onLongPress: () => onToggleFavorite(ch),
        );
      },
    );

    if (topTabs) {
      return ColoredBox(
        color: c.panel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _GroupTabs(
              groups: groups,
              selected: group,
              byGroup: byGroup,
              currentId: currentId,
              colors: c,
              onTap: onGroupChanged,
            ),
            Divider(height: 1, thickness: 1, color: c.divider),
            Expanded(child: list),
          ],
        ),
      );
    }

    return ColoredBox(
      color: c.panel,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _GroupColumn(
            width: groupW,
            groups: groups,
            selected: group,
            byGroup: byGroup,
            currentId: currentId,
            compact: compact,
            colors: c,
            onTap: onGroupChanged,
          ),
          Expanded(child: list),
        ],
      ),
    );
  }
}

/// Flat search results.
class LiveSearchResults extends StatelessWidget {
  const LiveSearchResults({
    super.key,
    required this.query,
    required this.results,
    required this.currentId,
    required this.favoriteIds,
    required this.statusOf,
    required this.dark,
    required this.compact,
    required this.onSelect,
    required this.onToggleFavorite,
  });

  final String query;
  final List<IptvChannel> results;
  final String? currentId;
  final Set<String> favoriteIds;
  final IptvChannelStatus Function(IptvChannel) statusOf;
  final bool dark;
  final bool compact;
  final ValueChanged<IptvChannel> onSelect;
  final ValueChanged<IptvChannel> onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final c = LiveColors.of(context, dark: dark);
    if (results.isEmpty) {
      return ColoredBox(
        color: c.panel,
        child: Center(
          child: Text('没有找到「$query」', style: TextStyle(color: c.sub)),
        ),
      );
    }
    return ColoredBox(
      color: c.panel,
      child: ListView.builder(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: results.length,
        itemBuilder: (context, i) {
          final ch = results[i];
          return LiveChannelTile(
            channel: ch,
            selected: ch.id == currentId,
            favorite: favoriteIds.contains(ch.id),
            status: statusOf(ch),
            dark: dark,
            compact: compact,
            onTap: () => onSelect(ch),
            onLongPress: () => onToggleFavorite(ch),
          );
        },
      ),
    );
  }
}

/// Search box shown above the channel list.
class LiveSearchBar extends StatelessWidget {
  /// Total height of the bar (padding + field).
  static const double height = 48;

  const LiveSearchBar({
    super.key,
    required this.controller,
    required this.dark,
    required this.onChanged,
    required this.onClose,
  });

  final TextEditingController controller;
  final bool dark;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = LiveColors.of(context, dark: dark);
    return ColoredBox(
      color: c.panel,
      child: SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: c.field,
                    borderRadius: BorderRadius.circular(19),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.search, size: 18, color: c.tertiary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: controller,
                          autofocus: true,
                          onChanged: onChanged,
                          textInputAction: TextInputAction.search,
                          style: TextStyle(color: c.title, fontSize: 14),
                          cursorColor: c.marker,
                          decoration: InputDecoration(
                            isCollapsed: true,
                            border: InputBorder.none,
                            hintText: '频道名 / 拼音首字母，如 yssj',
                            hintStyle: TextStyle(
                              color: c.tertiary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                      if (controller.text.isNotEmpty)
                        GestureDetector(
                          onTap: () {
                            controller.clear();
                            onChanged('');
                          },
                          child: Icon(
                            Icons.cancel,
                            size: 16,
                            color: c.tertiary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              TextButton(
                onPressed: onClose,
                style: TextButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(52, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: Text('取消', style: TextStyle(color: c.sub)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LiveErrorPane extends StatelessWidget {
  const LiveErrorPane({
    super.key,
    required this.message,
    required this.onRetry,
    required this.onPickSource,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onPickSource;

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.wifi_off, size: 40, color: colors.textTertiary),
            const SizedBox(height: 12),
            Text(
              '频道列表加载失败',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              children: [
                FilledButton(onPressed: onRetry, child: const Text('重试')),
                OutlinedButton(
                  onPressed: onPickSource,
                  child: const Text('数据来源'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Category column: one compact row per category, with a slim auto-hiding
/// scrollbar and a bottom fade so it is obvious there is more below.
class _GroupColumn extends StatefulWidget {
  const _GroupColumn({
    required this.width,
    required this.groups,
    required this.selected,
    required this.byGroup,
    required this.currentId,
    required this.compact,
    required this.colors,
    required this.onTap,
  });

  final double width;
  final List<String> groups;
  final String selected;
  final Map<String, List<IptvChannel>> byGroup;
  final String? currentId;
  final bool compact;
  final LiveColors colors;
  final ValueChanged<String> onTap;

  @override
  State<_GroupColumn> createState() => _GroupColumnState();
}

class _GroupColumnState extends State<_GroupColumn> {
  final _ctl = ScrollController();
  bool _moreBelow = false;

  @override
  void initState() {
    super.initState();
    _ctl.addListener(_check);
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _check() {
    if (!mounted || !_ctl.hasClients) return;
    final more = _ctl.position.extentAfter > 4;
    if (more != _moreBelow) setState(() => _moreBelow = more);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final c = w.colors;
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());

    return SizedBox(
      width: w.width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.group,
          // A hairline between the two columns keeps them visually apart.
          border: Border(right: BorderSide(color: c.divider)),
        ),
        child: Stack(
          children: [
            // A slim scrollbar that only shows while scrolling (it used to be
            // always visible and sat on top of the category counts). The
            // platform's own default scrollbar is turned off to avoid two.
            Scrollbar(
              controller: _ctl,
              thickness: 3,
              radius: const Radius.circular(2),
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context)
                    .copyWith(scrollbars: false),
                child: ListView.builder(
                  controller: _ctl,
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: w.groups.length,
                  itemBuilder: (context, i) {
                    final g = w.groups[i];
                    final selected = g == w.selected;
                    final list = w.byGroup[g] ?? const <IptvChannel>[];
                    final hasPlaying = list.any((ch) => ch.id == w.currentId);
                    final textColor = selected ? c.markerText : c.sub;
                    return InkWell(
                      onTap: () => w.onTap(g),
                      child: Container(
                        height: w.compact ? 38 : 42,
                        padding: EdgeInsets.only(
                          left: w.compact ? 8 : 10,
                          // Room for the scrollbar thumb, so it never covers
                          // the count.
                          right: 10,
                        ),
                        decoration: BoxDecoration(
                          color: selected ? c.groupSelected : null,
                          border: Border(
                            left: BorderSide(
                              width: 3,
                              color: selected ? c.marker : Colors.transparent,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            if (g == kLiveFavoriteGroup)
                              const Padding(
                                padding: EdgeInsets.only(right: 2),
                                child: Icon(
                                  Icons.star_rounded,
                                  size: 13,
                                  color: Color(0xFFFFB300),
                                ),
                              ),
                            Expanded(
                              child: Text(
                                g,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: textColor,
                                  fontWeight: selected || hasPlaying
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  fontSize: w.compact ? 12.5 : 13.5,
                                ),
                              ),
                            ),
                            Text(
                              '${list.length}',
                              style: TextStyle(
                                color: c.tertiary,
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            if (_moreBelow)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 36,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [c.group.withValues(alpha: 0), c.group],
                      ),
                    ),
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: c.tertiary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Portrait phone: categories as a horizontally scrolling strip of chips.
///
/// The selected chip is kept in view, a fade on the right edge hints that
/// there are more, and mouse users can drag or use the wheel.
class _GroupTabs extends StatefulWidget {
  const _GroupTabs({
    required this.groups,
    required this.selected,
    required this.byGroup,
    required this.currentId,
    required this.colors,
    required this.onTap,
  });

  final List<String> groups;
  final String selected;
  final Map<String, List<IptvChannel>> byGroup;
  final String? currentId;
  final LiveColors colors;
  final ValueChanged<String> onTap;

  @override
  State<_GroupTabs> createState() => _GroupTabsState();
}

class _GroupTabsState extends State<_GroupTabs> {
  static const double _height = 46;

  final _ctl = ScrollController();
  final Map<String, GlobalKey> _keys = {};
  bool _moreRight = false;

  @override
  void initState() {
    super.initState();
    _ctl.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reveal(animate: false);
      _check();
    });
  }

  @override
  void didUpdateWidget(covariant _GroupTabs old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _check() {
    if (!mounted || !_ctl.hasClients) return;
    final more = _ctl.position.extentAfter > 4;
    if (more != _moreRight) setState(() => _moreRight = more);
  }

  void _reveal({bool animate = true}) {
    final ctx = _keys[widget.selected]?.currentContext;
    if (!mounted || ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.5,
      duration: animate ? const Duration(milliseconds: 220) : Duration.zero,
      curve: Curves.easeOut,
    );
  }

  /// Mouse wheel scrolls the strip sideways.
  void _onPointerSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || !_ctl.hasClients) return;
    final p = _ctl.position;
    final target = (_ctl.offset + e.scrollDelta.dy).clamp(
      p.minScrollExtent,
      p.maxScrollExtent,
    );
    _ctl.jumpTo(target);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final c = w.colors;
    return SizedBox(
      height: _height,
      child: Stack(
        children: [
          Listener(
            onPointerSignal: _onPointerSignal,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                scrollbars: false,
                dragDevices: {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.trackpad,
                  PointerDeviceKind.stylus,
                },
              ),
              child: SingleChildScrollView(
                controller: _ctl,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    for (final g in w.groups)
                      Padding(
                        key: _keys.putIfAbsent(g, GlobalKey.new),
                        padding: const EdgeInsets.only(right: 8),
                        child: _chip(g),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (_moreRight)
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              width: 28,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [c.panel.withValues(alpha: 0), c.panel],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _chip(String g) {
    final w = widget;
    final c = w.colors;
    final selected = g == w.selected;
    final list = w.byGroup[g] ?? const <IptvChannel>[];
    final hasPlaying = list.any((ch) => ch.id == w.currentId);
    return Center(
      child: Material(
        color: selected ? c.groupSelected : c.group,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected
                ? c.marker.withValues(alpha: 0.7)
                : Colors.transparent,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => w.onTap(g),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (g == kLiveFavoriteGroup)
                  const Padding(
                    padding: EdgeInsets.only(right: 3),
                    child: Icon(
                      Icons.star_rounded,
                      size: 14,
                      color: Color(0xFFFFB300),
                    ),
                  ),
                Text(
                  g,
                  style: TextStyle(
                    color: selected ? c.markerText : c.sub,
                    fontWeight: selected || hasPlaying
                        ? FontWeight.w700
                        : FontWeight.w500,
                    fontSize: 13.5,
                    height: 1.2,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  '${list.length}',
                  style: TextStyle(
                    color: c.tertiary,
                    fontSize: 10.5,
                    height: 1.2,
                  ),
                ),
                if (hasPlaying && !selected) ...[
                  const SizedBox(width: 5),
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: c.marker,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
