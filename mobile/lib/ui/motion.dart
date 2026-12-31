import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../generated/design_tokens.dart';
import 'palette.dart';

/// 元件的動態都從這裡拿，時間與曲線只用 [ApTime]。
///
/// 規則：只在使用者做了事、或同一個東西換了內容時動；第一次出現不動。
/// 減少動態效果時直接到最後的樣子。金額不滑動、不滾動。

/// iPhone 的「減少動態效果」和 Android 的停用動畫是兩個不同的旗標。包在最外層以後，
/// 裡面一律只問 `MediaQuery.disableAnimationsOf`，路由、面板與圖表都能跟著系統切換。
class ApMotionScope extends StatelessWidget {
  const ApMotionScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final reduce = View.of(context)
        .platformDispatcher
        .accessibilityFeatures
        .reduceMotion;
    return MediaQuery(
      data: reduce ? media.copyWith(disableAnimations: true) : media,
      child: _TapGuard(child: child),
    );
  }
}

/// 卡片收起來以後，下面的內容會移上來。這段時間再點同一個地方不算，連按兩下的第二下才
/// 不會打開剛好移上來的東西。滑動照常；點了別的地方就表示不是連按，之後也照常。
/// 和網頁的 `holdPress` 相同。
void apHoldTap(BuildContext context) =>
    context.findAncestorStateOfType<_TapGuardState>()?.hold();

class _TapGuard extends StatefulWidget {
  const _TapGuard({required this.child});

  final Widget child;

  @override
  State<_TapGuard> createState() => _TapGuardState();
}

class _TapGuardState extends State<_TapGuard> {
  /// 這麼久以前按的，和收起來的卡片無關，那是它自己不見的。
  static const _recent = Duration(seconds: 1);

  /// 收起來的動作，加上連按兩下的人第二下大多在的時間。
  static final _wait = ApTime.exit + const Duration(milliseconds: 500);

  /// 同一根手指連按兩下，位置會差一點。
  static const _finger = 24.0;

  final _second = _SecondTap();

  /// 剛剛按在哪裡。[_holding] 時再點這裡不算。
  Offset? _pressed;
  bool _holding = false;
  Timer? _timer;

  void _remember(Offset? at, bool holding, [Duration? time]) {
    _pressed = at;
    _holding = holding;
    _timer?.cancel();
    _timer = time == null ? null : Timer(time, () => _remember(null, false));
  }

  void hold() {
    if (_pressed case final at?) _remember(at, true, _wait);
  }

  void _onDown(PointerDownEvent event) {
    if (_pressed case final at?
        when _holding && (event.position - at).distance <= _finger) {
      _second.addPointer(event);
    } else {
      _remember(event.position, false, _recent);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _second.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Listener(onPointerDown: _onDown, child: widget.child);
}

/// 收下「點一下」：手指放開時算它的，下面的按鈕就收不到。移動了是滑動，讓給別人。
class _SecondTap extends OneSequenceGestureRecognizer {
  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent) resolve(GestureDisposition.accepted);
    stopTrackingIfPointerNoLongerDown(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'second tap';
}

/// [time]，使用者減少動態效果時是零。
Duration apTime(BuildContext context, Duration time) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : time;

/// 按住時縮一點點，和網頁的 `active:scale` 相同。[on] 是現在能不能按。
class ApPress extends StatefulWidget {
  const ApPress({
    super.key,
    this.on = true,
    this.scale = .98,
    required this.child,
  });

  final bool on;
  final double scale;
  final Widget child;

  @override
  State<ApPress> createState() => _ApPressState();
}

class _ApPressState extends State<ApPress> {
  bool _down = false;

  void _set(bool down) {
    if (down != _down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _set(true),
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: AnimatedScale(
      scale: _down && widget.on ? widget.scale : 1,
      duration: apTime(context, ApTime.press),
      child: widget.child,
    ),
  );
}

/// 平板右半邊：選了另一筆時，新的內容淡入。位置不變，所以不滑動；第一次出現不動。
///
/// 和切換分頁一樣從 64% 開始，整塊才不會先閃成空白。
class ApSwap extends StatefulWidget {
  const ApSwap({super.key, required this.id, required this.child});

  /// 正在看的那一筆，換了才淡入。
  final Object? id;
  final Widget child;

  @override
  State<ApSwap> createState() => _ApSwapState();
}

class _ApSwapState extends State<ApSwap> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: ApTime.toggle,
    value: 1,
  );
  late final _shown = _clock
      .drive(CurveTween(curve: ApTime.ease))
      .drive(Tween(begin: .64, end: 1.0));

  @override
  void didUpdateWidget(ApSwap old) {
    super.didUpdateWidget(old);
    if (old.id == widget.id) return;
    MediaQuery.disableAnimationsOf(context)
        ? _clock.value = 1
        : _clock.forward(from: 0);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _shown, child: widget.child);
}

/// 展開與收合。[open] 由外面記住；收好以後 [child] 會從畫面拿掉。
///
/// 裡面有輸入欄時給 [keep]，填到一半收起來再打開，內容還在。
class ApExpand extends StatefulWidget {
  const ApExpand({
    super.key,
    required this.open,
    this.keep = false,
    required this.child,
  });

  final bool open;
  final bool keep;
  final Widget child;

  @override
  State<ApExpand> createState() => _ApExpandState();
}

class _ApExpandState extends State<ApExpand>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: ApTime.expand,
    reverseDuration: ApTime.exit,
    value: widget.open ? 1 : 0,
  )..addStatusListener(_onStatus);
  late final _size = CurvedAnimation(
    parent: _controller,
    curve: ApTime.ease,
    reverseCurve: ApTime.ease.flipped,
  );

  // 收好了才把內容拿掉。
  void _onStatus(AnimationStatus status) {
    if (status.isDismissed) setState(() {});
  }

  @override
  void didUpdateWidget(ApExpand old) {
    super.didUpdateWidget(old);
    if (old.open == widget.open) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = widget.open ? 1 : 0;
    } else {
      widget.open ? _controller.forward() : _controller.reverse();
    }
  }

  @override
  void dispose() {
    _size.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final closed = !widget.open && _controller.isDismissed;
    if (closed && !widget.keep) return const SizedBox(width: double.infinity);
    return Offstage(
      offstage: closed,
      child: TickerMode(
        enabled: !closed,
        child: IgnorePointer(
          ignoring: !widget.open,
          child: ExcludeSemantics(
            excluding: !widget.open,
            child: AnimatedBuilder(
              animation: _size,
              builder: (context, child) => ClipRect(
                // 展開完就不裁切，裡面卡片的陰影才不會被切掉。
                clipBehavior: _controller.isCompleted
                    ? Clip.none
                    : Clip.hardEdge,
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: _size.value,
                  child: child,
                ),
              ),
              child: FadeTransition(opacity: _size, child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}

/// 亮一下再淡掉的深淺：前半停著，後半淡掉，和網頁的 `glow()` 相同。[t] 是 0 到 1。
///
/// 減少動態時停留一樣久，只是不淡出：拿掉的是動作，不是「哪裡變了」。
double apGlow(double t, {required bool still}) => t >= 1
    ? 0
    : still || t < .5
    ? 1
    : 2 - t * 2;

/// 標示用的控制器。系統移除動畫時，Flutter 會把一般的縮短到 5%，標示要照樣停滿。
AnimationController apGlowController(TickerProvider vsync) =>
    AnimationController(
      vsync: vsync,
      duration: ApTime.mark,
      animationBehavior: AnimationBehavior.preserve,
      value: 1,
    );

/// 包住會跟著記帳變動的重要數字，和網頁的 `<Live>` 相同：值變了就直接換成新的，
/// 底色亮一下。
///
/// 不滑動、不跑過中間的值：那些都不是帳上的金額。看的對象換了（別的月份、別本帳）
/// 要換 key，才不會當成同一個數字變了。隱藏金額時外面不要放這個，否則看得出剛才有變。
class ApLive extends StatefulWidget {
  const ApLive({
    super.key,
    required this.value,
    this.color,
    required this.child,
  });

  final num value;

  /// 放在天空上時給 `apSkyPalette(sky).fresh`：淺色主題的晚上，天空也是深的。
  final Color? color;
  final Widget child;

  @override
  State<ApLive> createState() => _ApLiveState();
}

class _ApLiveState extends State<ApLive> with SingleTickerProviderStateMixin {
  late final _glow = apGlowController(this);

  @override
  void didUpdateWidget(ApLive old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _glow.forward(from: 0);
  }

  @override
  void dispose() {
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _GlowPainter(
      _glow,
      widget.color ?? context.ap.fresh,
      still: MediaQuery.disableAnimationsOf(context),
    ),
    child: widget.child,
  );
}

class _GlowPainter extends CustomPainter {
  const _GlowPainter(this.glow, this.color, {required this.still})
    : super(repaint: glow);

  final Animation<double> glow;
  final Color color;
  final bool still;

  @override
  void paint(Canvas canvas, Size size) {
    final strength = apGlow(glow.value, still: still);
    if (strength <= 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        // 左右各多一點，數字才不會貼著邊。只是畫出去，不佔位置。
        const EdgeInsets.symmetric(horizontal: 8)
            .inflateRect(Offset.zero & size),
        const Radius.circular(ApCorner.tag),
      ),
      Paint()..color = color.withValues(alpha: color.a * strength),
    );
  }

  @override
  bool shouldRepaint(_GlowPainter old) =>
      old.color != color || old.still != still;
}
