import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import '../l10n.dart';
import 'money_format.dart';
import 'motion.dart';
import 'palette.dart';

/// 預算長條：從左填滿＝已花。
///
/// [value] 是已花的比例（1 是剛好用完，可以超過 1）；[kept] 是還沒扣的固定支出，
/// 畫斜線；[today] 是今天在這個月的位置。80% 起變琥珀色，超出的部分加斜線。
class ApProgress extends StatelessWidget {
  const ApProgress({
    super.key,
    required this.value,
    this.kept = 0,
    this.today,
    this.height = 10,
    this.color,
    this.track,
    this.semanticsLabel,
  });

  final double value;
  final double kept;
  final double? today;
  final double height;

  /// 已花的顏色，預設是文字色。放在天空上時給 `ApSky.route`。
  final Color? color;
  final Color? track;

  /// 開頭說這是什麼的進度，例如「餐飲」。
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final spent = value.isFinite ? math.max(0.0, value) : 0.0;
    final warn = spent >= .8;
    String percent(double part) => formatMoney((part * 100).round());
    final words = [
      ?semanticsLabel,
      spent > 1
          ? trKey('uiAppProgressOver', {'over': percent(spent - 1)})
          : trKey('uiAppProgressUsed', {'used': percent(spent)}),
      if (kept > 0) trKey('uiAppProgressKept', {'kept': percent(kept)}),
    ];
    return Semantics(
      label: words.join('，'),
      // 第一次直接畫好，之後花的錢變了才走過去，和網頁的 .ui-progress-track 相同。
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: spent),
        duration: apTime(context, ApTime.chart),
        curve: ApTime.ease,
        builder: (context, shown, _) => CustomPaint(
          size: Size(double.infinity, height + 8),
          painter: _ProgressPainter(
            value: shown,
            kept: math.max(0, kept),
            today: today,
            height: height,
            fill: color ?? (warn ? p.warn : p.text),
            track: track ?? p.surface2,
            tick: color ?? p.text,
            gap: p.surface,
            direction: Directionality.of(context),
          ),
        ),
      ),
    );
  }
}

class _ProgressPainter extends CustomPainter {
  const _ProgressPainter({
    required this.value,
    required this.kept,
    required this.today,
    required this.height,
    required this.fill,
    required this.track,
    required this.tick,
    required this.gap,
    required this.direction,
  });

  final double value;
  final double kept;
  final double? today;
  final double height;
  final Color fill;
  final Color track;
  final Color tick;
  final Color gap;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final top = (size.height - height) / 2;
    final bar = Rect.fromLTWH(0, top, size.width, height);
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(bar, Radius.circular(height / 2)))
      ..drawRect(bar, Paint()..color = track);
    final over = value > 1;
    // 超出時整條代表已花的錢，後面那一段斜線是超出預算的部分。
    final solid = over ? size.width / value : size.width * value;
    canvas.drawRect(
      Rect.fromLTWH(0, top, solid, height),
      Paint()..color = fill,
    );
    if (over) {
      _stripes(canvas, Rect.fromLTRB(solid + 2, top, size.width, top + height));
    } else if (kept > 0) {
      final end = math.min(size.width, solid + size.width * kept);
      if (end > solid + 2) {
        _stripes(canvas, Rect.fromLTRB(solid + 2, top, end, top + height));
      }
    }
    canvas.restore();
    final at = today;
    if (at != null) {
      final x = (size.width * at.clamp(0, 1)).clamp(1.5, size.width - 1.5);
      // 外圍留一圈底色，壓在同色的長條上也看得到。
      canvas
        ..drawRect(
          Rect.fromLTWH(x - 2.5, 0, 5, size.height),
          Paint()..color = gap,
        )
        ..drawRect(
          Rect.fromLTWH(x - 1, 0, 2, size.height),
          Paint()..color = tick,
        );
    }
  }

  void _stripes(Canvas canvas, Rect area) {
    canvas
      ..save()
      ..clipRect(area);
    final paint = Paint()
      ..color = fill
      ..strokeWidth = 2;
    final lean = area.height * .47;
    for (var x = area.left - lean; x < area.right + lean; x += 5) {
      canvas.drawLine(
        Offset(x, area.bottom + 1),
        Offset(x + lean, area.top - 1),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ProgressPainter old) =>
      old.value != value ||
      old.kept != kept ||
      old.today != today ||
      old.height != height ||
      old.fill != fill ||
      old.track != track ||
      old.tick != tick ||
      old.gap != gap;
}
