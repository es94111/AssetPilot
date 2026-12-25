// 首頁最上面的整片天空，以及跟著捲動換底色的頂欄。
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../generated/design_tokens.dart';
import 'chart_theme.dart';
import 'sky_painter.dart';

/// 依時間與深淺色主題選天空：深色主題固定用夜晚。
ApSky apSkyFor(double hour, Brightness brightness) =>
    brightness == Brightness.dark ? ApSky.night : ApSky.at(hour);

/// 天空是深色的（文字用白色）。
bool apSkyIsDark(ApSky sky) => sky == ApSky.night;

/// 天空上的提醒色要跟天空配，不是跟主題配：淺色主題的晚上，天空也是深的。
ApPalette apSkyPalette(ApSky sky) =>
    apSkyIsDark(sky) ? ApPalette.dark : ApPalette.light;

/// 狀態列圖示的深淺，配合後面的底色。
SystemUiOverlayStyle apOverlayStyle({required bool darkBackground}) =>
    (darkBackground ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
        .copyWith(
          statusBarColor: ApPalette.light.surface.withValues(alpha: 0),
          systemStatusBarContrastEnforced: false,
        );

/// 讓天空裡的元件（航線、大數字）拿到目前的天空。
class ApSkyScope extends InheritedWidget {
  const ApSkyScope({super.key, required this.sky, required super.child});

  final ApSky sky;

  static ApSky of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ApSkyScope>()?.sky ??
      (ApChartTheme.of(context) == ApPalette.dark ? ApSky.night : ApSky.day);

  @override
  bool updateShouldNotify(ApSkyScope old) => old.sky != sky;
}

/// 一片天空，內容疊在上面。高度跟著內容，底部多留 [tail] 融進頁面。
///
/// 多出來的 [tail] 會畫在下一個區塊的後面，所以下一張卡片會蓋住山腳。
/// 一般直接用 [ApSkyPage]；自己排版時才單獨用這個。
class ApSkyHero extends StatelessWidget {
  const ApSkyHero({
    super.key,
    required this.sky,
    required this.child,
    this.topInset = 0,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.tail = 36,
  });

  final ApSky sky;
  final Widget child;

  /// 上面留給狀態列與頂欄的高度。
  final double topInset;
  final EdgeInsets padding;
  final double tail;

  @override
  Widget build(BuildContext context) {
    final palette = ApChartTheme.of(context);
    final scale = chartTextScale(context);
    return ApSkyScope(
      sky: sky,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 往下拉超過頂端時，露出來的還是天空
          Positioned(
            left: 0,
            right: 0,
            top: -_overscroll,
            height: _overscroll + 1,
            child: ColoredBox(color: sky.colors.first),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            bottom: -tail,
            child: ExcludeSemantics(
              child: RepaintBoundary(
                child: LayoutBuilder(
                  builder: (context, box) => CustomPaint(
                    size: box.biggest,
                    isComplex: true,
                    painter: ApSkyPainter(
                      sky: sky,
                      ground: palette.bg,
                      clear: _textAreas(box.biggest, scale),
                    ),
                  ),
                ),
              ),
            ),
          ),
          RepaintBoundary(
            child: DefaultTextStyle.merge(
              style: TextStyle(color: sky.text),
              child: Padding(
                padding: padding.copyWith(top: padding.top + topInset),
                child: child,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const _overscroll = 600.0;

  // 大數字、頂欄與航線標籤的大概位置，星星不放在這些字的後面。
  List<Rect> _textAreas(Size size, double scale) {
    final w = size.width, h = size.height;
    return [
      Rect.fromLTRB(0, 0, w, topInset - 48),
      Rect.fromLTRB(0, topInset - 48, 160, topInset),
      Rect.fromLTRB(w - 160, topInset - 48, w, topInset),
      Rect.fromLTRB(
        0,
        topInset,
        math.min(w, 250 * scale),
        topInset + 126 * scale,
      ),
      Rect.fromLTRB(w - 130, h - 240, w, h - 130),
      Rect.fromLTRB(0, h - 128, w, h),
    ];
  }
}

/// 首頁的捲動外殼：天空跟著內容捲走，頂欄固定在上面。
///
/// - 在最上面時，頂欄沒有底色，直接看到天空。
/// - 開始捲動後，頂欄鋪上和天空頂端一樣的顏色，字不會和內容疊在一起。
/// - 天空完全捲走後，頂欄換成頁面底色，狀態列圖示跟著換深淺。
class ApSkyPage extends StatefulWidget {
  const ApSkyPage({
    super.key,
    required this.hour,
    required this.barBuilder,
    required this.hero,
    required this.slivers,
    this.controller,
    this.physics,
    this.barHeight = 48,
    this.horizontal = 16,
    this.brightness,
  });

  /// 帳本時區的時間，可以有小數（伺服器 `/api/home` 的 `hour`）。
  final double hour;

  /// 頂欄的內容。`color` 是目前該用的文字與圖示顏色。
  final Widget Function(BuildContext context, Color color) barBuilder;

  /// 天空裡的內容，通常是大數字加 `ApRoute`。
  final Widget hero;

  /// 天空下面的內容。
  final List<Widget> slivers;

  final ScrollController? controller;
  final ScrollPhysics? physics;
  final double barHeight;
  final double horizontal;

  /// 沒給就看目前主題。
  final Brightness? brightness;

  @override
  State<ApSkyPage> createState() => _ApSkyPageState();
}

class _ApSkyPageState extends State<ApSkyPage> {
  ScrollController? _own;
  final _heroKey = GlobalKey();
  // 只有這兩個值變了才重畫頂欄，其他時候捲動不重建任何東西
  final _look = ValueNotifier<({double coverage, bool leftSky})>((
    coverage: 0,
    leftSky: false,
  ));
  double _inset = 0;

  ScrollController get _scroll =>
      widget.controller ?? (_own ??= ScrollController());

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(ApSkyPage old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      (old.controller ?? _own)?.removeListener(_onScroll);
      _scroll.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _own?.dispose();
    _look.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients || _scroll.positions.length != 1) return;
    final hero = _heroKey.currentContext?.findRenderObject() as RenderBox?;
    // 捲得很遠時天空已經被回收，那也算離開天空
    final height = hero != null && hero.hasSize ? hero.size.height : 0.0;
    _look.value = (
      coverage: (_scroll.offset / 12).clamp(0.0, 1.0),
      leftSky: _scroll.offset > 0 && _scroll.offset > height - _inset,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = ApChartTheme.of(context);
    final dark =
        widget.brightness == Brightness.dark ||
        (widget.brightness == null && palette.bg.computeLuminance() < 0.2);
    final sky = apSkyFor(
      widget.hour,
      dark ? Brightness.dark : Brightness.light,
    );
    final inset = MediaQuery.paddingOf(context).top + widget.barHeight;
    _inset = inset;

    return Stack(
      children: [
        Positioned.fill(
          child: CustomScrollView(
            controller: _scroll,
            physics: widget.physics,
            // 後面的卡片要蓋在天空的山腳上
            paintOrder: SliverPaintOrder.lastIsTop,
            slivers: [
              SliverToBoxAdapter(
                child: ApSkyHero(
                  key: _heroKey,
                  sky: sky,
                  topInset: inset,
                  padding: EdgeInsets.symmetric(horizontal: widget.horizontal),
                  child: widget.hero,
                ),
              ),
              ...widget.slivers,
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: inset,
          child: ValueListenableBuilder(
            valueListenable: _look,
            builder: (context, look, _) => ApSkyBar(
              sky: sky,
              palette: palette,
              coverage: look.coverage,
              leftSky: look.leftSky,
              darkTheme: dark,
              padding: EdgeInsets.fromLTRB(
                widget.horizontal,
                inset - widget.barHeight,
                widget.horizontal,
                0,
              ),
              builder: widget.barBuilder,
            ),
          ),
        ),
      ],
    );
  }
}

/// 頂欄本身。[coverage] 是底色的不透明度，[leftSky] 是天空已經捲走。
class ApSkyBar extends StatelessWidget {
  const ApSkyBar({
    super.key,
    required this.sky,
    required this.palette,
    required this.coverage,
    required this.leftSky,
    required this.darkTheme,
    required this.padding,
    required this.builder,
  });

  final ApSky sky;
  final ApPalette palette;
  final double coverage;
  final bool leftSky, darkTheme;
  final EdgeInsets padding;
  final Widget Function(BuildContext context, Color color) builder;

  @override
  Widget build(BuildContext context) {
    final color = leftSky ? palette.text : sky.text;
    final background = leftSky ? palette.bg : sky.colors.first;
    // 頂欄底色照天空最上面那一段的漸層，剛開始捲動時看不出接縫
    final lower = Color.lerp(sky.colors[0], sky.colors[1], 0.55)!;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: apOverlayStyle(
        darkBackground: leftSky ? darkTheme : apSkyIsDark(sky),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: coverage,
            child: AnimatedContainer(
              duration: chartReduceMotion(context)
                  ? Duration.zero
                  : ApTime.expand,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [background, leftSky ? background : lower],
                ),
                border: Border(
                  bottom: BorderSide(
                    color: leftSky
                        ? palette.line
                        : palette.line.withValues(alpha: 0),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: padding,
            child: DefaultTextStyle.merge(
              style: TextStyle(color: color),
              child: IconTheme.merge(
                data: IconThemeData(color: color),
                child: builder(context, color),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
