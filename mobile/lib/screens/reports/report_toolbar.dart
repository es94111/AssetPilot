import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'custom_range.dart';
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
    final range = await pickCustomRange(
      context,
      title: trKey('uiReportsPeriodCustom'),
      doneLabel: trKey('uiAppReportsCustomDone'),
      initial: source.range,
      today: today,
      check: (range) =>
          range.from.compareTo(range.to) > 0 ? trKey('uiTxReversed') : null,
    );
    if (range == null) return;
    source.show(period: ReportPeriod.custom, range: range);
  }
}
