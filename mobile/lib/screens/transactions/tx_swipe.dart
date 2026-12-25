import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';

/// 左滑之後的一個動作。
class TxSwipeAction {
  const TxSwipeAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool danger;
}

/// 左滑露出動作，一定要再按一次才會執行，滑到底也不會直接刪除。
///
/// 同一時間只打開一列，由 [open] 記住是哪一列。
class TxSwipe extends StatefulWidget {
  const TxSwipe({
    super.key,
    required this.id,
    required this.open,
    required this.actions,
    required this.child,
  });

  final String id;
  final ValueNotifier<String?> open;

  /// 空的就不能滑，例如唯讀帳本。
  final List<TxSwipeAction> actions;
  final Widget child;

  @override
  State<TxSwipe> createState() => _TxSwipeState();
}

class _TxSwipeState extends State<TxSwipe> with SingleTickerProviderStateMixin {
  static const _actionWidth = 80.0;

  late final _slide = AnimationController(vsync: this, duration: ApTime.toggle);

  double get _width => _actionWidth * widget.actions.length;

  @override
  void initState() {
    super.initState();
    widget.open.addListener(_follow);
  }

  @override
  void didUpdateWidget(TxSwipe old) {
    super.didUpdateWidget(old);
    if (widget.actions.isEmpty) _slide.value = 0;
  }

  @override
  void dispose() {
    widget.open.removeListener(_follow);
    _slide.dispose();
    super.dispose();
  }

  void _follow() {
    if (widget.open.value != widget.id && _slide.value > 0) _settle(false);
  }

  void _settle(bool opened) {
    final target = opened ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _slide.value = target;
    } else {
      _slide.animateTo(target, curve: ApTime.ease);
    }
  }

  void _close() {
    if (widget.open.value == widget.id) widget.open.value = null;
    _settle(false);
  }

  void _end(DragEndDetails details) {
    final speed = details.primaryVelocity ?? 0;
    final opened = speed.abs() > 300 ? speed < 0 : _slide.value > .4;
    if (opened) widget.open.value = widget.id;
    if (!opened && widget.open.value == widget.id) widget.open.value = null;
    _settle(opened);
  }

  void _run(TxSwipeAction action) {
    _close();
    action.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.actions.isEmpty) return widget.child;
    final p = context.ap;
    return Semantics(
      customSemanticsActions: {
        for (final action in widget.actions)
          CustomSemanticsAction(label: action.label): action.onPressed,
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => widget.open.value = widget.id,
        onHorizontalDragUpdate: (details) =>
            _slide.value -= details.delta.dx / _width,
        onHorizontalDragEnd: _end,
        onHorizontalDragCancel: _close,
        child: AnimatedBuilder(
          animation: _slide,
          child: ColoredBox(color: p.surface, child: widget.child),
          builder: (context, child) => Stack(
            children: [
              if (_slide.value > 0)
                Positioned.fill(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final action in widget.actions)
                        SizedBox(
                          width: _actionWidth,
                          child: _ActionButton(action, () => _run(action)),
                        ),
                    ],
                  ),
                ),
              Transform.translate(
                offset: Offset(-_slide.value * _width, 0),
                child: Stack(
                  children: [
                    child!,
                    // 打開的時候，按這一列是收起來，不是進明細。
                    if (_slide.value > 0)
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _close,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton(this.action, this.onTap);

  final TxSwipeAction action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final ink = action.danger ? ApPalette.light.surface : p.text;
    return Material(
      color: action.danger ? p.dangerSolid : p.surface2,
      child: InkWell(
        onTap: onTap,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3, // 寬度固定，字再大會被切掉
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(action.icon, size: 20, color: ink),
              const SizedBox(height: 2),
              Text(
                action.label,
                style: ApType.sub.copyWith(
                  color: ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
