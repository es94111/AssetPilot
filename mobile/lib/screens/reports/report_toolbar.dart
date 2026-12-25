import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart';
import 'report_model.dart';
import 'report_source.dart';
import 'report_words.dart';

/// 支出或收入、看哪一段期間。
class ReportToolbar extends StatelessWidget {
  const ReportToolbar({super.key, required this.source, required this.wide});

  final ReportSource source;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final kind = ApSegmented<ReportKind>(
      options: [
        (ReportKind.expense, trKey('featuresCommonExpense')),
        (ReportKind.income, trKey('featuresCommonIncome')),
      ],
      value: source.kind,
      onChanged: (value) => source.show(kind: value),
    );
    final period = _PeriodStepper(source);
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [kind, const SizedBox(height: 12), period],
      );
    }
    return Row(
      children: [
        Expanded(child: kind),
        const SizedBox(width: 16),
        Expanded(flex: 2, child: period),
      ],
    );
  }
}

/// `‹ [本月 12/1–12/24 ▾] ›`。箭頭看前後同樣長的一段。
class _PeriodStepper extends StatelessWidget {
  const _PeriodStepper(this.source);

  final ReportSource source;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final (:period, :range, :today) = (
      period: source.period,
      range: source.range,
      today: source.today,
    );
    VoidCallback? step(int direction) {
      final next = stepRange(period, range, today, direction);
      return next == null
          ? null
          : () => source.show(period: next.period, range: next.range);
    }

    return Row(
      children: [
        ApIconButton(
          icon: ApIcons.chevronLeft,
          label: trKey('uiReportsPrevious'),
          onPressed: step(-1),
        ),
        Expanded(
          child: MergeSemantics(
            child: Semantics(
              button: true,
              label: trKey('uiReportsPeriodLabel'),
              child: Material(
                color: p.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(ApCorner.control),
                  side: BorderSide(color: p.lineStrong),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const ValueKey('report-period'),
                  onTap: () => unawaited(_pick(context)),
                  child: Container(
                    constraints: const BoxConstraints(
                      minHeight: ApLayout.touch,
                    ),
                    padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
                    child: Row(
                      children: [
                        const SizedBox(width: 18),
                        Expanded(
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            children: [
                              Text(
                                periodName(period),
                                style: ApType.row.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                rangeText(range, today),
                                style: ApType.body.copyWith(color: p.text2),
                              ),
                            ],
                          ),
                        ),
                        Icon(ApIcons.chevronDown, size: 18, color: p.text2),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        ApIconButton(
          icon: ApIcons.chevronRight,
          label: trKey('uiReportsNext'),
          onPressed: step(1),
        ),
      ],
    );
  }

  Future<void> _pick(BuildContext context) async {
    final today = source.today;
    final chosen = await apPickOption<ReportPeriod>(
      context,
      title: trKey('uiReportsPeriodLabel'),
      value: source.period,
      options: [
        for (final period in ReportPeriod.values)
          ApOption(
            period,
            periodName(period),
            detail: period == ReportPeriod.custom
                ? trKey('uiAppReportsCustomHint')
                : rangeText(periodRange(period, today), today),
          ),
      ],
    );
    if (chosen == null || !context.mounted) return;
    if (chosen.value != ReportPeriod.custom) {
      return source.show(period: chosen.value);
    }
    final range = await apShowSheet<ReportRange>(
      context,
      title: trKey('uiReportsPeriodCustom'),
      builder: (_) => _CustomRange(initial: source.range, today: today),
    );
    if (range == null) return;
    source.show(period: ReportPeriod.custom, range: range);
  }
}

/// 自訂的起訖日，先放進目前看的這一段。
class _CustomRange extends StatefulWidget {
  const _CustomRange({required this.initial, required this.today});

  final ReportRange initial;
  final String today;

  @override
  State<_CustomRange> createState() => _CustomRangeState();
}

class _CustomRangeState extends State<_CustomRange> {
  late String _from = widget.initial.from, _to = widget.initial.to;

  Future<void> _pick(String now, ValueChanged<String> onPicked) async {
    final day = await apPickDate(
      context,
      initial: DateTime.parse(now),
      today: DateTime.parse(widget.today),
    );
    if (day != null && mounted) setState(() => onPicked(isoDay(day)));
  }

  @override
  Widget build(BuildContext context) {
    final reversed = _from.compareTo(_to) > 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlanPick(
            label: trKey('uiTxFrom'),
            value: fullDay(_from, widget.today),
            icon: ApIcons.calendarDays,
            onTap: () => unawaited(_pick(_from, (day) => _from = day)),
          ),
          const SizedBox(height: 16),
          PlanPick(
            label: trKey('uiTxTo'),
            value: fullDay(_to, widget.today),
            icon: ApIcons.calendarDays,
            error: reversed ? trKey('uiTxReversed') : null,
            onTap: () => unawaited(_pick(_to, (day) => _to = day)),
          ),
          const SizedBox(height: 20),
          ApButton(
            label: trKey('uiAppReportsCustomDone'),
            large: true,
            onPressed: reversed
                ? null
                : () => Navigator.pop(context, ReportRange(_from, _to)),
          ),
        ],
      ),
    );
  }
}
