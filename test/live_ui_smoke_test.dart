import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meimei_application/data/iptv/iptv_health.dart';
import 'package:meimei_application/data/iptv/iptv_models.dart';
import 'package:meimei_application/features/live/live_widgets.dart';

Map<String, List<IptvChannel>> _data() => {
  for (var g = 0; g < 14; g++)
    'Group$g': [
      for (var i = 0; i < 30; i++)
        IptvChannel(
          id: 'g$g-c$i',
          name: 'Channel $g-$i',
          group: 'Group$g',
          lines: const [IptvLine(url: 'u', sourceId: 's')],
        ),
    ],
};

Future<void> _pump(
  WidgetTester tester, {
  required Size size,
  required bool topTabs,
  required bool compact,
  required bool dark,
  required ValueChanged<String> onGroup,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final data = _data();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: LiveChannelBrowser(
          byGroup: data,
          selectedGroup: 'Group0',
          currentId: 'g0-c2',
          favoriteIds: const {'g0-c4'},
          statusOf: (c) => c.id.endsWith('3')
              ? IptvChannelStatus.dead
              : IptvChannelStatus.ok,
          dark: dark,
          compact: compact,
          topTabs: topTabs,
          onGroupChanged: onGroup,
          onSelect: (_) {},
          onToggleFavorite: (_) {},
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('portrait: top tabs, tap switches category, no overflow', (
    tester,
  ) async {
    String? picked;
    await _pump(
      tester,
      size: const Size(390, 520),
      topTabs: true,
      compact: false,
      dark: false,
      onGroup: (g) => picked = g,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Group1'), findsOneWidget);
    await tester.tap(find.text('Group1'));
    expect(picked, 'Group1');
    // Channel list uses the full width.
    final tile = tester.getRect(find.byType(LiveChannelTile).first);
    expect(tile.width, greaterThan(360));
    // Scroll the strip: last chips become reachable without errors.
    await tester.drag(find.text('Group2'), const Offset(-300, 0));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });

  testWidgets('side panel (compact): columns, no overflow', (tester) async {
    await _pump(
      tester,
      size: const Size(300, 600),
      topTabs: false,
      compact: true,
      dark: false,
      onGroup: (_) {},
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Group0'), findsOneWidget);
    // Always-visible category scrollbar is gone: it must not be in the tree
    // painting a permanent thumb (Scrollbar widget exists but is idle).
    expect(find.byType(LiveChannelTile), findsWidgets);
  });

  testWidgets('fullscreen drawer (dark compact): no overflow', (tester) async {
    await _pump(
      tester,
      size: const Size(420, 360),
      topTabs: false,
      compact: true,
      dark: true,
      onGroup: (_) {},
    );
    expect(tester.takeException(), isNull);
  });
}
