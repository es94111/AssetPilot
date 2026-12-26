import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart';
import 'report_data.dart';
import 'report_model.dart';
import 'report_source.dart';
import 'report_words.dart';

/// 先講答案：這段期間多少、比哪一段多或少、主要是哪一類。
class ReportHero extends StatelessWidget {
  const ReportHero(this.view, {super.key, this.wide = false});

  final ReportView view;

  /// 平板把小數字放在右邊。
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final small = ApType.sub.copyWith(color: p.text2);
    final ReportView(:data, :query, :kind, :range, :today) = view;
    final expense = kind == ReportKind.expense;
    final comparison = data.comparison;
    final than = comparison == null ? '' : thanText(range, comparison, today);
    final average = data.dailyAverage(range, today);
    ApMoney money(num value) =>
        ApMoney(value, currency: view.currency, fit: true);
    final facts = [
      if (comparison != null) (than, money(comparison.total)),
      // 舊的伺服器沒有每天的金額時，不寫 0。
      if (data.daily.isNotEmpty) ...[
        if (average != null)
          (
            trKey(
              expense ? 'uiReportsAverageExpense' : 'uiReportsAverageIncome',
            ),
            money(average),
          ),
        (
          trKey(expense ? 'uiReportsDaysExpense' : 'uiReportsDaysIncome'),
          Text(trKey('uiReportsDayCount', {'count': data.recordedDays})),
        ),
      ],
    ];
    final answer = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            trKey(expense ? 'uiReportsTotalExpense' : 'uiReportsTotalIncome', {
              'when': whenText(query.period, range, today),
            }),
            style: ApType.body.copyWith(color: p.text2),
          ),
        ),
        ApMoney.hero(
          data.total,
          key: const ValueKey('report-total'),
          currency: view.currency,
        ),
        if (!data.isEmpty && comparison != null) ...[
          const SizedBox(height: 2),
          PlanText(
            () => _conclusion(comparison, than),
            key: const ValueKey('report-conclusion'),
            style: ApType.row.copyWith(fontWeight: FontWeight.w600),
          ),
        ] else if (!data.isEmpty && data.compared)
          Text(
            trKey('uiReportsNothingBefore'),
            key: const ValueKey('report-conclusion'),
            style: ApType.body.copyWith(color: p.text2),
          ),
      ],
    );
    final detail = [
      if (!data.isEmpty) ...[
        if (facts.isNotEmpty) _Facts(facts),
        if (comparison != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_basis(comparison), style: small),
          ),
      ],
    ];
    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: detail,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: wide && detail.isNotEmpty
          ? Row(
              children: [
                Expanded(child: answer),
                const SizedBox(width: 24),
                Expanded(child: side),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                answer,
                if (detail.isNotEmpty) ...[const SizedBox(height: 14), side],
              ],
            ),
    );
  }

  /// 「用 12/1–12/24 和 11/1–11/24 比」。
  String _basis(ReportComparison comparison) {
    final ReportView(:range, :today) = view;
    final through = comparison.through;
    final until = through.compareTo(range.to) < 0 ? through : range.to;
    return trKey('uiReportsBasis', {
      'now': rangeText(ReportRange(range.from, until), today),
      'before': rangeText(comparison.range, today),
    });
  }

  String _conclusion(ReportComparison comparison, String than) {
    final change = clean(
      view.data.comparableTotal(view.range, comparison.through) -
          comparison.total,
    );
    final reason = reasonOf(view);
    return [
      changeText(view.kind, than, change, view.currency),
      if (reason != null) trKey('uiReportsMainly', {'name': groupName(reason)}),
    ].join();
  }
}

/// 三個小數字並排；字放大時改成一行一個。
class _Facts extends StatelessWidget {
  const _Facts(this.items);

  final List<(String, Widget)> items;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.textScalerOf(context).scale(16) >= 20) {
      return Column(
        children: [
          for (final (label, value) in items)
            PlanFact(
              label,
              value is ApMoney
                  ? ApMoney(value.value, currency: value.currency)
                  : value,
            ),
        ],
      );
    }
    final p = context.ap;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, (label, value)) in items.indexed)
          Expanded(
            child: MergeSemantics(
              child: Container(
                padding: EdgeInsets.only(left: index == 0 ? 0 : 12, right: 8),
                decoration: index == 0
                    ? null
                    : BoxDecoration(
                        border: Border(left: BorderSide(color: p.line)),
                      ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: ApType.sub.copyWith(color: p.text2)),
                    const SizedBox(height: 2),
                    DefaultTextStyle.merge(
                      style: ApType.amountRow,
                      child: value,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
