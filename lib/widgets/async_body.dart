import 'package:material_ui/material_ui.dart';

import '../core/theme/meimei_colors.dart';

class AsyncBody extends StatelessWidget {
  const AsyncBody({
    super.key,
    required this.loading,
    required this.error,
    required this.isEmpty,
    required this.onRetry,
    required this.child,
    this.emptyMessage = '暂无内容',
    this.skeleton,
  });

  final bool loading;
  final String? error;
  final bool isEmpty;
  final VoidCallback onRetry;
  final Widget child;
  final String emptyMessage;

  /// Shown instead of the spinner when [loading] && [isEmpty].
  final Widget? skeleton;

  @override
  Widget build(BuildContext context) {
    final body = _buildBody(context);
    // 只有带骨架屏的页面才做淡入，避免硬切；其它页面行为不变。
    if (skeleton == null) return body;
    final loadingSkeleton = loading && isEmpty;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOut,
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [...previous, ?current],
      ),
      child: KeyedSubtree(
        key: ValueKey<bool>(loadingSkeleton),
        child: body,
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (loading && isEmpty) {
      return skeleton ?? const Center(child: CircularProgressIndicator());
    }
    if (error != null && isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: .min,
            children: [
              const Icon(
                Icons.wifi_off_rounded,
                size: 64,
                color: MeimeiColors.textTertiary,
              ),
              const SizedBox(height: 16),
              const Text(
                '网络异常',
                textAlign: .center,
                style: TextStyle(
                  color: MeimeiColors.textPrimary,
                  fontSize: 16,
                  fontWeight: .w600,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                '请检查网络后重试',
                textAlign: .center,
                style: TextStyle(
                  color: MeimeiColors.textSecondary,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: onRetry,
                style: FilledButton.styleFrom(
                  backgroundColor: MeimeiColors.accentPrimary,
                ),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    if (isEmpty) {
      return Center(
        child: Text(
          emptyMessage,
          style: const TextStyle(color: MeimeiColors.textTertiary),
        ),
      );
    }
    return child;
  }
}
