// 用手指、滑鼠、鍵盤或報讀軟體在圖上移動，看每一點的數值。
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';
import 'chart_theme.dart';

/// iPhone 左緣留給返回手勢的寬度。
const double kBackGestureEdge = 20;

/// 這個起點可不可以拖曳看數值。[x] 是整個畫面的座標。
bool scrubAllowedAt(
  double x,
  double screenWidth, {
  required TargetPlatform platform,
  EdgeInsets gestureInsets = EdgeInsets.zero,
}) {
  final left = math.max(
    platform == TargetPlatform.iOS ? kBackGestureEdge : 0.0,
    gestureInsets.left,
  );
  return x >= left && x <= screenWidth - gestureInsets.right;
}

/// 水平移動超過 8、而且比垂直移動明顯，才接手；其他時候讓頁面照常捲動。
class ChartDragRecognizer extends HorizontalDragGestureRecognizer {
  ChartDragRecognizer({super.debugOwner, required this.allowed});

  bool Function(Offset globalPosition) allowed;
  Offset _from = Offset.zero, _now = Offset.zero;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      allowed(event.position) && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _from = _now = event.position;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    _now = event.position;
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    final moved = _now - _from;
    return moved.dx.abs() > 8 && moved.dx.abs() > moved.dy.abs() * 1.3;
  }
}

/// 包住繪圖區，負責選到哪一點。
///
/// 放手後讀數保留 2 秒；鍵盤與報讀軟體選的會一直留著。
class ApChartScrub extends StatefulWidget {
  const ApChartScrub({
    super.key,
    required this.count,
    required this.indexAt,
    required this.selected,
    required this.onSelected,
    required this.semanticsLabel,
    required this.describe,
    required this.child,
    this.initial,
    this.onActivate,
    this.onPick,
    this.actions = const {},
    this.exposePoints = true,
  });

  /// 有幾個點可以選。
  final int count;

  /// 手指的位置對應到第幾點，不在任何一點上時回傳 null。
  final int? Function(Offset position, Size size) indexAt;

  final int? selected;
  final ValueChanged<int?> onSelected;

  /// 報讀軟體先念的一句摘要。
  final String semanticsLabel;

  /// 第幾點要念什麼。
  final String Function(int index) describe;

  /// 再點一次已經選到的那一點，或在上面按 Enter。
  final ValueChanged<int>? onActivate;

  /// 點了哪一點，或在上面按 Enter。拖曳經過的不算。給了就取代 [onActivate]，由頁面
  /// 記住選了誰，自己決定要不要打開。
  final ValueChanged<int>? onPick;

  /// 還沒選時，報讀軟體與鍵盤從哪一點開始，預設最後一點。
  final int? initial;

  /// 報讀軟體的額外動作，例如「看表格」。
  final Map<CustomSemanticsAction, VoidCallback> actions;

  /// 每一點由 [child] 自己提供報讀文字時設成 false（例如月曆格）。
  final bool exposePoints;

  final Widget child;

  @override
  State<ApChartScrub> createState() => _ApChartScrubState();
}

class _ApChartScrubState extends State<ApChartScrub> {
  Timer? _release;
  bool _focused = false;
  int? _picked;

  int get _start => widget.initial ?? widget.count - 1;

  @override
  void dispose() {
    _release?.cancel();
    super.dispose();
  }

  /// 一次輕觸加上餘震約 70 毫秒，換得比這更快會連成一片嗡嗡聲，中間的就不震。
  static const _tickGap = Duration(milliseconds: 80);
  Duration? _ticked;

  void _tick(Duration? at) {
    final last = _ticked;
    if (at != null && last != null && at - last < _tickGap) return;
    _ticked = at;
    HapticFeedback.selectionClick();
  }

  void _pick(Offset position, {Duration? drag, bool toggle = false}) {
    _release?.cancel();
    final size = context.size;
    if (size == null || widget.count == 0) return;
    final next = widget.indexAt(position, size);
    final keep = widget.onPick != null;
    if (toggle && !keep && next != null && next == widget.selected) {
      if (widget.onActivate case final open?) return open(next);
    }
    _picked = toggle && !keep && next == widget.selected ? null : next;
    if (_picked == null && widget.selected != null) widget.onSelected(null);
    if (_picked == null) return;
    if (toggle) widget.onPick?.call(next!);
    if (next == widget.selected) return;
    if (drag != null) _tick(drag);
    widget.onSelected(next);
  }

  void _letGo() {
    _release?.cancel();
    if (_picked == null) return;
    _picked = null;
    _release = Timer(const Duration(seconds: 2), () {
      if (mounted && !_focused) widget.onSelected(null);
    });
  }

  void _step(int delta) {
    if (widget.count == 0) return;
    _release?.cancel();
    final now = widget.selected;
    widget.onSelected(
      now == null ? _start : (now + delta).clamp(0, widget.count - 1),
    );
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || widget.count == 0) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      _step(-1);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      _step(1);
    } else if (key == LogicalKeyboardKey.home) {
      widget.onSelected(0);
    } else if (key == LogicalKeyboardKey.end) {
      widget.onSelected(widget.count - 1);
    } else if (key == LogicalKeyboardKey.enter &&
        widget.selected != null &&
        (widget.onPick ?? widget.onActivate) != null) {
      (widget.onPick ?? widget.onActivate)!(widget.selected!);
    } else if (key == LogicalKeyboardKey.escape && widget.selected != null) {
      widget.onSelected(null);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final palette = ApChartTheme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final insets = MediaQuery.systemGestureInsetsOf(context);
    bool allowed(Offset p) => scrubAllowedAt(
      p.dx,
      width,
      platform: defaultTargetPlatform,
      gestureInsets: insets,
    );
    final at = widget.selected ?? _start;
    final points = widget.exposePoints && widget.count > 0;

    return Semantics(
      container: true,
      explicitChildNodes: !widget.exposePoints,
      label: widget.semanticsLabel,
      value: points ? widget.describe(at) : null,
      increasedValue: points && at < widget.count - 1
          ? widget.describe(at + 1)
          : null,
      decreasedValue: points && at > 0 ? widget.describe(at - 1) : null,
      onIncrease: points && at < widget.count - 1
          ? () => widget.onSelected(at + 1)
          : null,
      onDecrease: points && at > 0 ? () => widget.onSelected(at - 1) : null,
      onTap: points && widget.onActivate != null
          ? () => widget.onActivate!(at)
          : null,
      customSemanticsActions: widget.actions.isEmpty ? null : widget.actions,
      child: Focus(
        canRequestFocus: widget.count > 0,
        includeSemantics: false,
        onKeyEvent: _key,
        onFocusChange: (focused) {
          setState(() => _focused = focused);
          if (!focused) widget.onSelected(null);
        },
        child: MouseRegion(
          onHover: (e) {
            if (e.kind == PointerDeviceKind.mouse) _pick(e.localPosition);
          },
          onExit: (_) => _focused ? null : widget.onSelected(null),
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            gestures: {
              ChartDragRecognizer:
                  GestureRecognizerFactoryWithHandlers<ChartDragRecognizer>(
                    () =>
                        ChartDragRecognizer(debugOwner: this, allowed: allowed),
                    (r) => r
                      ..allowed = allowed
                      ..dragStartBehavior = DragStartBehavior.down
                      ..onStart = ((d) => _pick(
                        d.localPosition,
                        drag: d.sourceTimeStamp ?? Duration.zero,
                      ))
                      ..onUpdate = ((d) => _pick(
                        d.localPosition,
                        drag: d.sourceTimeStamp ?? Duration.zero,
                      ))
                      ..onEnd = ((_) => _letGo())
                      ..onCancel = _letGo,
                  ),
              TapGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                    () => TapGestureRecognizer(debugOwner: this),
                    (r) => r.onTapUp = (d) {
                      _pick(d.localPosition, toggle: true);
                      _letGo();
                    },
                  ),
            },
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(ApCorner.tag),
                border: _focused
                    ? Border.all(
                        color: palette.focus,
                        width: 2,
                        strokeAlign: BorderSide.strokeAlignOutside,
                      )
                    : null,
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// 第一次出現時播一次 0→1，之後資料更新不再播。
///
/// 減少動態、或正在捲動清單時直接顯示完整的圖。
class ApReveal extends StatefulWidget {
  const ApReveal({super.key, required this.builder});
  final Widget Function(BuildContext context, double progress) builder;

  @override
  State<ApReveal> createState() => _ApRevealState();
}

class _ApRevealState extends State<ApReveal>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: ApTime.chart,
  );
  late final _curve = CurvedAnimation(parent: _controller, curve: ApTime.ease);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still =
        chartReduceMotion(context) ||
        (Scrollable.maybeOf(context)?.position.isScrollingNotifier.value ??
            false);
    if (still) {
      _controller.value = 1;
    } else if (!_started) {
      _controller.forward();
    }
    _started = true;
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _curve,
    builder: (context, _) => widget.builder(context, _curve.value),
  );
}
