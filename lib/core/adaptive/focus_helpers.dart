import 'package:material_ui/material_ui.dart';

import 'adaptive_scope.dart';
import 'form_factor.dart';
import '../theme/meimei_colors.dart';

/// Wraps a child with TV/desktop-friendly focus chrome (visible border on focus).
class FocusableTile extends StatefulWidget {
  const FocusableTile({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius = 12,
    this.focusNode,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double borderRadius;
  final FocusNode? focusNode;

  @override
  State<FocusableTile> createState() => _FocusableTileState();
}

class _FocusableTileState extends State<FocusableTile> {
  late final FocusNode _node = widget.focusNode ?? FocusNode(debugLabel: 'FocusableTile');
  bool _ownedNode = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _ownedNode = widget.focusNode == null;
    _node.addListener(_onFocus);
  }

  void _onFocus() {
    if (_focused != _node.hasFocus) {
      setState(() => _focused = _node.hasFocus);
    }
  }

  @override
  void dispose() {
    _node.removeListener(_onFocus);
    if (_ownedNode) _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final metrics = AdaptiveScope.maybeOf(context);
    final needsRing = metrics?.formFactor.needsDirectionalFocus ?? false;

    return Focus(
      focusNode: _node,
      child: GestureDetector(
        onTap: () {
          _node.requestFocus();
          widget.onTap?.call();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          transform: _focused && needsRing
              ? (Matrix4.identity()..scaleByDouble(1.04, 1.04, 1.04, 1))
              : Matrix4.identity(),
          transformAlignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            border: Border.all(
              color: _focused && needsRing
                  ? MeimeiColors.accentPrimary
                  : Colors.transparent,
              width: needsRing ? 3 : 0,
            ),
            boxShadow: _focused && needsRing
                ? [
                    BoxShadow(
                      color: MeimeiColors.accentPrimary.withValues(alpha: 0.35),
                      blurRadius: 16,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
