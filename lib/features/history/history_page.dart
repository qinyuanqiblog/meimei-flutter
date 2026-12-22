import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/meimei_palette.dart';
import '../../state/history_store.dart';
import '../../widgets/poster_image.dart';

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key, required this.onOpenMovie});

  final ValueChanged<String> onOpenMovie;

  static String _relTime(int ms) {
    final diff = DateTime.now().millisecondsSinceEpoch - ms;
    if (diff < 60000) return '刚刚';
    if (diff < 3600000) return '${diff ~/ 60000}分钟前';
    if (diff < 86400000) return '${diff ~/ 3600000}小时前';
    if (diff < 604800000) return '${diff ~/ 86400000}天前';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.month}月${d.day}日';
  }

  static String _clock(double seconds) {
    final s = seconds.floor().clamp(0, 999999);
    final m = s ~/ 60;
    final sec = s % 60;
    return '${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<HistoryStore>();
    final colors = MeimeiPalette.of(context);
    return Scaffold(
      backgroundColor: colors.bgPrimary,
      appBar: AppBar(
        title: const Text('观看记录'),
        backgroundColor: colors.bgPrimary,
        actions: [
          if (store.items.isNotEmpty)
            TextButton(
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('清空观看记录？'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('取消'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('清空'),
                      ),
                    ],
                  ),
                );
                if (ok == true && context.mounted) {
                  await store.clear();
                }
              },
              child: const Text('清空'),
            ),
        ],
      ),
      body: store.items.isEmpty
          ? Center(
              child: Text(
                '暂无观看记录',
                style: TextStyle(color: colors.textTertiary),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: store.items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final item = store.items[i];
                final pct = item.duration > 0
                    ? (item.progress / item.duration).clamp(0.0, 1.0)
                    : 0.0;
                final pctLabel = item.duration > 0
                    ? '已看 ${(pct * 100).round()}%'
                    : null;
                return Dismissible(
                  key: ValueKey(item.id),
                  direction: .endToStart,
                  background: Container(
                    alignment: .centerRight,
                    padding: const EdgeInsets.only(right: 16),
                    decoration: BoxDecoration(
                      color: colors.error,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.delete, color: Colors.white),
                  ),
                  onDismissed: (_) => store.remove(item.id),
                  child: Material(
                    color: colors.bgCard,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => onOpenMovie(item.id),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: colors.border),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 56,
                              height: 80,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: PosterImage(url: item.coverUrl),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: .start,
                                children: [
                                  Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: .ellipsis,
                                    style: TextStyle(
                                      fontWeight: .w700,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    item.episodeName,
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      if (pctLabel != null)
                                        _badge(pctLabel, colors),
                                      if (item.completed)
                                        _badge('已看完', colors, ghost: true),
                                      if (!item.completed && item.progress > 0)
                                        _badge('可续播', colors, ghost: true),
                                      _badge(_relTime(item.updatedAt), colors, ghost: true),
                                    ],
                                  ),
                                  if (item.duration > 0) ...[
                                    const SizedBox(height: 8),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(3),
                                      child: LinearProgressIndicator(
                                        value: pct,
                                        minHeight: 4,
                                        backgroundColor: colors.border,
                                        color: colors.accent,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${_clock(item.progress)} / ${_clock(item.duration)}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: colors.textTertiary,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            Icon(Icons.chevron_right, color: colors.textTertiary),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }

  static Widget _badge(String text, MeimeiPalette colors, {bool ghost = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: ghost ? colors.bgSecondary : colors.accent.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          color: ghost ? colors.textSecondary : colors.accent,
          fontWeight: .w600,
        ),
      ),
    );
  }
}
