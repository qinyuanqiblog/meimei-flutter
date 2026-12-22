import 'package:material_ui/material_ui.dart';

import 'adaptive_scope.dart';

/// Centers content and clamps width on very wide desktop (Kazumi-style density).
class AdaptivePageFrame extends StatelessWidget {
  const AdaptivePageFrame({
    super.key,
    required this.child,
    this.padding,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final metrics = AdaptiveScope.of(context);
    final maxW = metrics.contentMaxWidth;
    final pad = padding ?? EdgeInsets.symmetric(horizontal: metrics.pagePadding);

    Widget body = Padding(padding: pad, child: child);
    if (maxW == null) return body;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxW),
        child: body,
      ),
    );
  }
}
