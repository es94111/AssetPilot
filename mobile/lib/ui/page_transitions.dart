import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';

/// App 裡每一次換頁都用這個，不直接用 [MaterialPageRoute]。
///
/// 一般的頁面照平台的樣子前進與返回。新增、修改這類要按 ✕ 離開的表單給
/// `fullscreenDialog: true`，iPhone 和 Android 都從底下升起，和網頁的面板同一個方向。
class ApPageRoute<T> extends MaterialPageRoute<T> {
  ApPageRoute({required super.builder, super.settings, super.fullscreenDialog});

  /// iPhone 的「減少動態效果」不會讓路由變快，只把畫面停住的話，返回時舊的頁面會
  /// 留在原地半秒才消失，所以時間也要是 0。
  bool get _still => MediaQuery.disableAnimationsOf(navigator!.context);

  /// Android 內建的轉場一律從旁邊進來，表單自己從底下升起。
  bool get _rises => fullscreenDialog && !_apple(navigator!.context);

  @override
  Duration get transitionDuration => _still
      ? Duration.zero
      : _rises
      ? ApTime.sheet
      : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration => _still
      ? Duration.zero
      : _rises
      ? ApTime.exit
      : super.reverseTransitionDuration;

  /// Android 16 起，返回手勢會同時送給每一個導覽最上面的那一頁
  /// （flutter/flutter#152323）。藏在別的分頁，或被整頁、面板、對話框蓋住的，
  /// 都不能跟著關掉。
  @override
  bool get popGestureEnabled => super.popGestureEnabled && _reachable;

  bool get _reachable {
    final inner = navigator!.context;
    final section = inner
        .findAncestorWidgetOfExactType<NavigatorPopHandler<Object?>>();
    if (section != null && !section.enabled) return false;
    Route<Object?>? top;
    inner.findAncestorStateOfType<NavigatorState>()?.popUntil((route) {
      top = route;
      return true;
    });
    return top?.isFirst ?? true;
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // 平台那一層還是要留著：表單上面再打開別頁時，由它負責讓開。
    final page = super.buildTransitions(
      context,
      _rises ? kAlwaysCompleteAnimation : animation,
      secondaryAnimation,
      child,
    );
    return _rises ? _Rise(animation: animation, child: page) : page;
  }
}

bool _apple(BuildContext context) => switch (Theme.of(context).platform) {
  TargetPlatform.iOS || TargetPlatform.macOS => true,
  _ => false,
};

/// 整頁從底下升起，不淡入：兩頁都半透明的話，字會疊在一起。關閉時一開始就動，
/// 不會先停一下。
class _Rise extends StatefulWidget {
  const _Rise({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  State<_Rise> createState() => _RiseState();
}

class _RiseState extends State<_Rise> {
  late final _curve = CurvedAnimation(
    parent: widget.animation,
    curve: ApTime.ease,
    reverseCurve: ApTime.ease.flipped,
  );

  @override
  void dispose() {
    _curve.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SlideTransition(
    position: _curve.drive(Tween(begin: const Offset(0, 1), end: Offset.zero)),
    child: widget.child,
  );
}

/// 平台預設的前進與返回。系統要求減少動態效果時直接切換。
class ApPageTransitionsTheme extends PageTransitionsTheme {
  /// [background] 是兩頁交接時露出來的底色，要和頁面相同。不給的話 Android 會用
  /// 卡片的白色，每次換頁都閃一下。
  ApPageTransitionsTheme(Color background)
    : super(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(
            fallbackColor: background,
          ),
          TargetPlatform.iOS: const CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: const CupertinoPageTransitionsBuilder(),
        },
      );

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (!MediaQuery.disableAnimationsOf(context)) {
      return super.buildTransitions(
        route,
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }

    if (_apple(context)) {
      // The Cupertino builder also handles the edge-swipe gesture. Keep it
      // and hold the visual transition at rest instead of removing the builder.
      return const CupertinoPageTransitionsBuilder().buildTransitions(
        route,
        context,
        kAlwaysCompleteAnimation,
        kAlwaysDismissedAnimation,
        child,
      );
    }
    return child;
  }

  @override
  DelegatedTransitionBuilder? delegatedTransition(TargetPlatform platform) {
    final delegate = super.delegatedTransition(platform);
    if (delegate == null) return null;
    return (context, animation, secondaryAnimation, allowSnapshotting, child) =>
        MediaQuery.disableAnimationsOf(context)
        ? child
        : delegate(
            context,
            animation,
            secondaryAnimation,
            allowSnapshotting,
            child,
          );
  }
}

/// 整個畫面換成另一個時，舊的蓋在上面淡掉，新的從第一格就是完整的。
///
/// 兩層都半透明，中間會透出底色。[fades] 說的是現在這個 [child] 離開的時候要不要
/// 淡掉，false 就是馬上不見。
class ApFadeAway extends StatelessWidget {
  const ApFadeAway({super.key, required this.fades, required this.child});

  final bool fades;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: fades && !MediaQuery.disableAnimationsOf(context)
        ? ApTime.sheet
        : Duration.zero,
    layoutBuilder: (current, previous) =>
        Stack(fit: StackFit.expand, children: [?current, ...previous]),
    transitionBuilder: (child, animation) => DualTransitionBuilder(
      animation: animation,
      forwardBuilder: (_, _, child) => child!,
      reverseBuilder: (_, leaving, child) => AnimatedBuilder(
        animation: leaving,
        // 正在離開的不能再按，報讀軟體也直接讀新的畫面。
        builder: (_, child) => IgnorePointer(
          ignoring: !leaving.isDismissed,
          child: ExcludeSemantics(
            excluding: !leaving.isDismissed,
            child: child,
          ),
        ),
        child: FadeTransition(
          opacity: leaving.drive(
            Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: ApTime.ease)),
          ),
          child: child,
        ),
      ),
      child: child,
    ),
    child: child,
  );
}

/// 同一頁裡換到下一個或上一個，例如教學的上一課、下一課。
///
/// 舊的先淡掉，新的才從前進的方向滑進來，兩邊的字不會疊在一起。[index] 變大是
/// 往前，變小是往回。
class ApStep extends StatefulWidget {
  const ApStep({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<ApStep> createState() => _ApStepState();
}

class _ApStepState extends State<ApStep> {
  bool _onward = true;

  @override
  void didUpdateWidget(ApStep old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _onward = widget.index > old.index;
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : ApTime.sheet,
    layoutBuilder: (current, previous) => Stack(
      alignment: Alignment.topCenter,
      children: [...previous, ?current],
    ),
    transitionBuilder: (child, animation) {
      final entering = child.key == ValueKey(widget.index);
      final from = entering == _onward ? 24.0 : -24.0;
      // 前三成只看得到舊的淡出，後七成只看得到新的淡入。
      final shown = animation.drive(
        CurveTween(curve: Interval(entering ? .3 : .7, 1)),
      );
      return AnimatedBuilder(
        animation: animation,
        builder: (_, child) => Transform.translate(
          offset: Offset(
            from * (1 - ApTime.ease.transform(animation.value)),
            0,
          ),
          child: child,
        ),
        child: FadeTransition(opacity: shown, child: child),
      );
    },
    child: KeyedSubtree(key: ValueKey(widget.index), child: widget.child),
  );
}
