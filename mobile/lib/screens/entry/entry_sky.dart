import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../brand.dart';
import '../../ui/charts/charts.dart';
import '../../ui/charts/plane.dart';
import '../../ui/charts/sky_hero.dart' show apOverlayStyle;
import '../../ui/charts/sky_painter.dart';
import '../../ui/ui.dart';

/// 還沒登入時的時間。這時不知道帳本的時區，所以用手機的。測試會換掉。
@visibleForTesting
DateTime Function() entryClock = DateTime.now;

/// 還沒登入的頁面：一整片天空，[child] 疊在中間，下面是起飛的航線。
///
/// 天空跟著手機的時間換清晨、白天、黃昏、夜晚，深色主題固定用夜晚。
/// 內容比螢幕高時整頁一起捲動。[footer] 在天空下面，用頁面的底色。
class EntryPage extends StatefulWidget {
  const EntryPage({super.key, required this.child, this.footer});

  final Widget child;
  final Widget? footer;

  @override
  State<EntryPage> createState() => _EntryPageState();
}

class _EntryPageState extends State<EntryPage> {
  double _hour = _now();
  late final Timer _timer;

  static double _now() {
    final now = entryClock();
    return now.hour + now.minute / 60;
  }

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      final next = _now();
      if (ApSky.at(next) != ApSky.at(_hour)) setState(() => _hour = next);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final media = MediaQuery.of(context);
    final sky = apSkyFor(_hour, Theme.of(context).brightness);
    final height = media.size.height;
    // 內容最寬 360。用留白限制寬度，先算高度時才會用到同樣的寬。
    final side = math.max(20.0, (media.size.width - 360) / 2);
    // 手機橫放時高度不夠，不畫航線。
    final flies = height >= 480;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: apOverlayStyle(darkBackground: apSkyIsDark(sky)),
      child: Scaffold(
        backgroundColor: p.bg,
        body: ApSkyScope(
          sky: sky,
          child: CustomScrollView(
            physics: const ClampingScrollPhysics(),
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Column(
                  children: [
                    Expanded(
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: ExcludeSemantics(
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  isComplex: true,
                                  painter: _EntrySkyPainter(sky, p.bg),
                                ),
                              ),
                            ),
                          ),
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    side,
                                    media.padding.top + 24,
                                    side,
                                    16,
                                  ),
                                  child: Center(
                                    child: DefaultTextStyle.merge(
                                      style: TextStyle(color: sky.text),
                                      child: widget.child,
                                    ),
                                  ),
                                ),
                              ),
                              if (flies)
                                EntryFlight(
                                  height: (height * .1).clamp(48, 112),
                                ),
                              SizedBox(
                                height: flies
                                    ? (height * .1).clamp(72, 116)
                                    : 88,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    ?widget.footer,
                    SizedBox(height: media.padding.bottom),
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

/// 天空本身，星星避開中間的文字。
class _EntrySkyPainter extends CustomPainter {
  const _EntrySkyPainter(this.sky, this.ground);

  final ApSky sky;
  final Color ground;

  @override
  void paint(Canvas canvas, Size size) {
    final width = math.min(size.width, 320.0);
    ApSkyPainter(
      sky: sky,
      ground: ground,
      clear: [
        Rect.fromLTWH(
          (size.width - width) / 2,
          size.height * .16,
          width,
          size.height * .6,
        ),
      ],
      // 和網頁一樣避開中間的標誌與按鈕。
      clouds: size.width < ApLayout.tablet
          ? const [(x: .84, y: .07, reach: 78), (x: .04, y: .3, reach: 56)]
          : const [
              (x: .8, y: .14, reach: 112),
              (x: .16, y: .26, reach: 90),
              (x: .84, y: .44, reach: 66),
            ],
    ).paint(canvas, size);
    // 高度不是整數時，和下面的頁面之間會透出一條天空的顏色。
    canvas.drawRect(
      Rect.fromLTRB(0, size.height - 2, size.width, size.height + 1),
      Paint()..color = ground,
    );
  }

  @override
  bool shouldRepaint(_EntrySkyPainter old) =>
      old.sky != sky || old.ground != ground;
}

/// 標誌：藍天圓角方塊裡的三片金色羽翼，和網頁的 `public/logo.svg` 是同一張。
class EntryMark extends StatelessWidget {
  const EntryMark({super.key, this.size = 104});

  final double size;

  @override
  Widget build(BuildContext context) => ApIcon(ApIconName.logo, size: size);
}

/// 從左邊的山起飛的航線，飛機停在 76% 的地方。座標和網頁的 EntryFlight 相同。
///
/// 起飛在打開 App 時播一次，啟動畫面換到登入頁不會再飛一遍。減少動態效果時
/// 直接畫好。
class EntryFlight extends StatefulWidget {
  const EntryFlight({super.key, required this.height});

  final double height;

  @override
  State<EntryFlight> createState() => _EntryFlightState();
}

class _EntryFlightState extends State<EntryFlight> {
  static bool _flown = false;
  final bool _still = _flown;

  @override
  void initState() {
    super.initState();
    _flown = true;
  }

  @override
  Widget build(BuildContext context) {
    final sky = ApSkyScope.of(context);
    return ExcludeSemantics(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: TweenAnimationBuilder(
          tween: Tween<double>(begin: 0, end: 1),
          duration: _still || MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : ApTime.chart,
          curve: ApTime.ease,
          builder: (context, progress, _) => CustomPaint(
            painter: _FlightPainter(
              sky.route,
              apSkyPalette(sky).planeLine,
              progress,
            ),
          ),
        ),
      ),
    );
  }
}

class _FlightPainter extends CustomPainter {
  const _FlightPainter(this.line, this.plane, this.progress);

  final Color line;

  /// 飛機的外框。
  final Color plane;
  final double progress;

  // 1000×100 的畫布，前三個數字是起點，之後每四個是一段平滑曲線。
  static Path _flown(double w, double h) {
    double x(double v) => v / 1000 * w;
    double y(double v) => v / 100 * h;
    final path = Path()..moveTo(x(0), y(104));
    var from = const Offset(0, 104);
    var handle = const Offset(40, 100);
    for (final (hx, hy, tx, ty) in const [
      (60.0, 78.0, 96.0, 72.0),
      (190.0, 66.0, 250.0, 60.0),
      (330.0, 46.0, 410.0, 42.0),
      (520.0, 38.0, 590.0, 32.0),
      (690.0, 22.0, 760.0, 21.0),
    ]) {
      path.cubicTo(x(handle.dx), y(handle.dy), x(hx), y(hy), x(tx), y(ty));
      from = Offset(tx, ty);
      handle = from * 2 - Offset(hx, hy);
    }
    return path;
  }

  static Path _ahead(double w, double h) => Path()
    ..moveTo(.79 * w, .19 * h)
    ..cubicTo(.84 * w, .16 * h, .87 * w, .06 * h, .91 * w, .02 * h)
    ..cubicTo(.95 * w, -.02 * h, .97 * w, -.04 * h, w, -.08 * h);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.5
      ..color = line;
    final metric = _flown(size.width, size.height).computeMetrics().first;
    canvas.drawPath(metric.extractPath(0, metric.length * progress), paint);
    final at = metric.getTangentForOffset(metric.length * progress)!;
    final dot = Paint()..color = line;
    for (final part in _ahead(size.width, size.height).computeMetrics()) {
      for (var d = 14.0; d < part.length; d += 9) {
        canvas.drawCircle(part.getTangentForOffset(d)!.position, 1.4, dot);
      }
    }
    paintPlane(
      canvas,
      at.position,
      -6 * math.pi / 180,
      math.min(52, size.width * .13),
      plane,
    );
  }

  @override
  bool shouldRepaint(_FlightPainter old) =>
      old.line != line || old.plane != plane || old.progress != progress;
}
