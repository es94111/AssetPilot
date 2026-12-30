import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/charts/charts.dart';
import '../../ui/charts/plane.dart';
import '../../ui/charts/sky_painter.dart';
import '../../ui/ui.dart';

enum GuideExample {
  lunch,
  budget,
  report,
  transfer,
  recurring,
  invest,
  import,
  home,
  calendar,
  invoice,
  goal,
  settings,
  people,
  security,
  tool,
  notice,
  data;

  IconData get icon => journey.$1;

  (IconData, IconData, IconData) get journey => switch (this) {
    lunch => (ApIcons.receiptText, ApIcons.wallet, ApIcons.listChecks),
    budget => (ApIcons.piggyBank, ApIcons.chartBar, ApIcons.circleCheck),
    report => (ApIcons.chartBar, ApIcons.filter, ApIcons.list),
    transfer => (ApIcons.arrowRightLeft, ApIcons.landmark, ApIcons.wallet),
    recurring => (ApIcons.calendarClock, ApIcons.clock, ApIcons.receiptText),
    invest => (ApIcons.chartLine, ApIcons.chartCandlestick, ApIcons.briefcase),
    import => (ApIcons.fileText, ApIcons.fileSpreadsheet, ApIcons.listChecks),
    home => (ApIcons.house, ApIcons.chartPie, ApIcons.listChecks),
    calendar => (ApIcons.calendarDays, ApIcons.calendar, ApIcons.receiptText),
    invoice => (ApIcons.receiptText, ApIcons.link, ApIcons.fileCheck),
    goal => (ApIcons.flag, ApIcons.piggyBank, ApIcons.circleCheck),
    settings => (ApIcons.settings, ApIcons.slidersHorizontal, ApIcons.check),
    people => (ApIcons.users, ApIcons.mail, ApIcons.shieldCheck),
    security => (ApIcons.shieldCheck, ApIcons.keyRound, ApIcons.circleCheck),
    tool => (ApIcons.plugZap, ApIcons.listChecks, ApIcons.circleCheck),
    notice => (ApIcons.bell, ApIcons.clock, ApIcons.bellRing),
    data => (ApIcons.databaseBackup, ApIcons.fileText, ApIcons.fileCheck),
  };
}

GuideExample guideExampleOf(String name) =>
    GuideExample.values.firstWhere((example) => example.name == name);

/// 示範內容完全取自固定範例。動畫進度只影響預覽，沒有帳本操作。
class GuideScene extends StatelessWidget {
  const GuideScene({
    super.key,
    required this.example,
    required this.progress,
    required this.label,
    this.standardScene = true,
    this.steps = const [],
  });

  final GuideExample example;
  final Animation<double> progress;
  final String label;
  final bool standardScene;
  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final sky = apSkyFor(12, Theme.of(context).brightness);
    return ClipRRect(
      borderRadius: BorderRadius.circular(ApCorner.card),
      child: SizedBox(
        height: 192,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: ApSkyPainter(
                sky: sky,
                ground: p.pageTint,
                clouds: const [(x: .86, y: .15, reach: 54)],
              ),
            ),
            Positioned(
              top: 5,
              left: 0,
              right: 0,
              height: 48,
              child: AnimatedBuilder(
                animation: progress,
                builder: (context, child) => CustomPaint(
                  painter: _FlightPath(
                    line: sky.route,
                    plane: apSkyPalette(sky).planeLine,
                    phase: ApTime.ease.transform(progress.value),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 45, 18, 12),
              child: Center(
                child: AnimatedBuilder(
                  animation: progress,
                  builder: (context, child) => ApCard(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: _example(context, progress.value),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _example(BuildContext context, double phase) {
    if (!standardScene) {
      return _JourneyExample(
        example: example,
        phase: phase,
        label: label,
        steps: steps,
      );
    }
    return switch (example) {
      GuideExample.lunch => _LunchExample(phase: phase),
      GuideExample.budget => _BudgetExample(phase: phase),
      GuideExample.report => _ReportExample(phase: phase),
      GuideExample.transfer => _StepExample(
        phase: phase,
        from: trKey('uiGuideBank'),
        to: trKey('uiGuideCash'),
        fromIcon: ApIcons.landmark,
        toIcon: ApIcons.wallet,
        result: r'NT$500',
      ),
      GuideExample.recurring => _StepExample(
        phase: phase,
        from: trKey('uiGuideMonth'),
        to: trKey('uiGuideRent'),
        fromIcon: ApIcons.calendarClock,
        toIcon: ApIcons.receiptText,
        result: r'NT$12,000',
      ),
      GuideExample.invest => _StepExample(
        phase: phase,
        from: trKey('uiGuideBuy'),
        to: trKey('uiGuideShares'),
        fromIcon: ApIcons.chartLine,
        toIcon: ApIcons.briefcase,
        result: trKey('uiGuideStock'),
        detail: trKey('uiGuideUnits'),
      ),
      GuideExample.import => _StepExample(
        phase: phase,
        from: 'CSV',
        to: trKey('uiGuideMatch'),
        fromIcon: ApIcons.fileText,
        toIcon: ApIcons.listChecks,
        result: trKey('uiGuidePreview'),
      ),
      _ => _JourneyExample(
        example: example,
        phase: phase,
        label: label,
        steps: steps,
      ),
    };
  }
}

class _JourneyExample extends StatelessWidget {
  const _JourneyExample({
    required this.example,
    required this.phase,
    required this.label,
    required this.steps,
  });

  final GuideExample example;
  final double phase;
  final String label;
  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final (from, action, to) = example.journey;
    final active = phase < .31
        ? 0
        : phase < .70
        ? 1
        : 2;
    final fill = _reveal(phase, .08, .92);
    return SizedBox(
      height: 103,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            active < steps.length ? steps[active] : label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ApType.row,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final (index, icon) in [from, action, to].indexed) ...[
                if (index != 0)
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(ApCorner.pill),
                      child: LinearProgressIndicator(
                        value: (fill * 2 - (index - 1)).clamp(0, 1),
                        minHeight: 3,
                        color: p.accent,
                        backgroundColor: p.line,
                      ),
                    ),
                  ),
                Container(
                  width: 39,
                  height: 39,
                  decoration: BoxDecoration(
                    color: index <= active ? p.accentSoft : p.surface2,
                    border: Border.all(
                      color: index == active ? p.accent : p.line,
                    ),
                    borderRadius: BorderRadius.circular(ApCorner.control),
                  ),
                  child: Icon(icon, size: 19, color: p.accentText),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

double _reveal(double phase, double start, double end) =>
    ApTime.ease.transform(((phase - start) / (end - start)).clamp(0.0, 1.0));

class _FlightPath extends CustomPainter {
  const _FlightPath({
    required this.line,
    required this.plane,
    required this.phase,
  });

  final Color line;
  final Color plane;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height * .92)
      ..cubicTo(
        size.width * .28,
        size.height * .92,
        size.width * .48,
        size.height * .34,
        size.width * .84,
        size.height * .34,
      );
    final route = path.computeMetrics().first;
    final distance = route.length * (.18 + .82 * phase);
    final paint = Paint()
      ..color = line
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(route.extractPath(0, distance), paint);
    final dot = Paint()..color = line;
    for (var offset = distance + 20; offset < route.length; offset += 8) {
      final tangent = route.getTangentForOffset(offset);
      if (tangent != null) canvas.drawCircle(tangent.position, 1.2, dot);
    }
    final at = route.getTangentForOffset(distance)!;
    paintPlane(canvas, at.position, -5 * math.pi / 180, 28, plane);
  }

  @override
  bool shouldRepaint(_FlightPath old) =>
      phase != old.phase || line != old.line || plane != old.plane;
}

class _LunchExample extends StatelessWidget {
  const _LunchExample({required this.phase});

  final double phase;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final takeoff = _reveal(phase, .41, .60);
    final arrival = _reveal(phase, .61, .96);
    return SizedBox(
      height: 103,
      child: Stack(
        alignment: Alignment.center,
        fit: StackFit.expand,
        children: [
          if (arrival < 1)
            Opacity(
              opacity: 1 - takeoff,
              child: Transform.translate(
                offset: Offset(0, -6 * takeoff),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      trKey('featuresCommonExpense'),
                      style: ApType.sub.copyWith(color: p.text2),
                    ),
                    Text(r'NT$120', style: ApType.title),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      alignment: WrapAlignment.center,
                      children: [
                        _Lozenge(
                          label: trKey('uiGuideCash'),
                          icon: ApIcons.wallet,
                          highlight: _reveal(phase, .03, .18),
                        ),
                        _Lozenge(
                          label: trKey('uiGuideFood'),
                          icon: ApIcons.utensils,
                          highlight: _reveal(phase, .19, .40),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (arrival > 0)
            Opacity(
              opacity: arrival,
              child: Transform.translate(
                offset: Offset(0, 8 * (1 - arrival)),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _DetailRow(
                      icon: ApIcons.utensils,
                      label: trKey('uiGuideLunch'),
                      detail: trKey('uiGuideCash'),
                      amount: '−NT\$120',
                    ),
                    const SizedBox(height: 9),
                    Center(
                      child: _Lozenge(
                        label: trKey('uiGuideFood'),
                        icon: ApIcons.circleCheck,
                        highlight: 1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BudgetExample extends StatelessWidget {
  const _BudgetExample({required this.phase});

  final double phase;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final spend = _reveal(phase, .16, .88);
    return SizedBox(
      height: 103,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(trKey('uiGuideBudget'), style: ApType.row),
          Text(r'NT$3,000', style: ApType.body.copyWith(color: p.text2)),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(ApCorner.pill),
            child: SizedBox(
              height: 7,
              child: ColoredBox(
                color: p.surface2,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FractionallySizedBox(
                    widthFactor: .04,
                    heightFactor: 1,
                    child: Transform.scale(
                      scaleX: spend,
                      alignment: AlignmentDirectional.centerStart.resolve(
                        Directionality.of(context),
                      ),
                      child: ColoredBox(color: p.expenseChart),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 7),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${trKey('uiGuideUsed')} NT\$${spend >= .8 ? '120' : '0'}',
                style: ApType.sub.copyWith(color: p.text2),
              ),
              Text(
                '${trKey('uiGuideLeft')} NT\$${spend >= .8 ? '2,880' : '3,000'}',
                style: ApType.sub.copyWith(color: p.accentText),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReportExample extends StatelessWidget {
  const _ReportExample({required this.phase});

  final double phase;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final select = _reveal(phase, .14, .40);
    final reveal = _reveal(phase, .50, .94);
    return SizedBox(
      height: 103,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            trKey('uiGuideReport'),
            style: ApType.sub.copyWith(color: p.text2),
          ),
          const SizedBox(height: 3),
          DecoratedBox(
            decoration: BoxDecoration(
              color: Color.lerp(p.surface, p.accentSoft, select),
              borderRadius: BorderRadius.circular(ApCorner.control),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: _DetailRow(
                icon: ApIcons.chartBar,
                label: trKey('uiGuideFood'),
                amount: r'NT$120',
              ),
            ),
          ),
          if (reveal > 0)
            Opacity(
              opacity: reveal,
              child: Transform.translate(
                offset: Offset(0, -4 * (1 - reveal)),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 22, top: 4),
                  child: _DetailRow(
                    icon: ApIcons.utensils,
                    label: trKey('uiGuideLunch'),
                    amount: '−NT\$120',
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StepExample extends StatelessWidget {
  const _StepExample({
    required this.phase,
    required this.from,
    required this.to,
    required this.fromIcon,
    required this.toIcon,
    required this.result,
    this.detail,
  });

  final double phase;
  final String from;
  final String to;
  final IconData fromIcon;
  final IconData toIcon;
  final String result;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final reveal = _reveal(phase, .20, .82);
    return SizedBox(
      height: 103,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.center,
            children: [
              _Lozenge(label: from, icon: fromIcon),
              Transform.translate(
                offset: Offset(3 * reveal, 0),
                child: Icon(ApIcons.arrowRight, color: p.accentText, size: 16),
              ),
              _Lozenge(label: to, icon: toIcon, highlight: reveal),
            ],
          ),
          const SizedBox(height: 7),
          Opacity(
            opacity: reveal,
            child: Text(
              detail == null ? result : '$result · $detail',
              style: ApType.row,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

class _Lozenge extends StatelessWidget {
  const _Lozenge({required this.label, required this.icon, this.highlight = 0});

  final String label;
  final IconData icon;
  final double highlight;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Color.lerp(p.surface2, p.accentSoft, highlight),
        borderRadius: BorderRadius.circular(ApCorner.pill),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: p.accentText),
            const SizedBox(width: 4),
            Text(label, style: ApType.sub),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.amount,
    this.detail,
  });

  final IconData icon;
  final String label;
  final String amount;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Row(
      children: [
        Icon(icon, color: p.accentText, size: 18),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: ApType.row),
              if (detail != null)
                Text(detail!, style: ApType.sub.copyWith(color: p.text2)),
            ],
          ),
        ),
        Text(amount, style: ApType.row),
      ],
    );
  }
}
