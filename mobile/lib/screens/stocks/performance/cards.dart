import 'package:material_ui/material_ui.dart';

import '../../../l10n.dart';
import '../../../ui/charts/charts.dart';
import '../../../ui/ui.dart';
import '../../plan/plan_widgets.dart' show PlanFact;
import '../invest_text.dart';
import 'report.dart';

/// 市值和投入的錢，兩條線中間就是賺賠。
class PerformanceTrend extends StatelessWidget {
  const PerformanceTrend({
    super.key,
    required this.report,
    required this.updating,
  });

  final PerformanceReport report;
  final bool updating;

  @override
  Widget build(BuildContext context) => ApCard(
    padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 沒有資料時圖表不寫標題，自己補上。
        if (report.dates.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Semantics(
              header: true,
              child: Text(trKey('uiInvestPerfTrend'), style: ApType.section),
            ),
          ),
        ValueListenableBuilder(
          valueListenable: amountsHidden,
          builder: (context, hidden, _) => ApLine(
            dates: [for (final date in report.dates) DateTime.parse(date)],
            series: [
              ApLineSeries(
                name: trKey('uiInvestMarketValue'),
                values: report.values,
              ),
              ApLineSeries(
                name: trKey('uiInvestPerfPaidIn'),
                values: report.paidIn,
                compare: true,
              ),
            ],
            style: ApNumberStyle.money(currency: report.currency),
            heading: trKey('uiInvestPerfTrend'),
            // 圖例寫的是最後一天的數字，說清楚是哪一天。
            summary: report.dates.lastOrNull?.replaceAll('-', '/'),
            height: 210,
            hidden: hidden,
            state: updating
                ? const ApChartState.loading()
                : const ApChartState.ready(),
            emptyText: trKey('uiInvestPerfNoTrend'),
          ),
        ),
        if (report.paidInExact && report.dates.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              trKey('uiInvestPerfTrendHint'),
              style: ApType.sub.copyWith(color: context.ap.text2),
            ),
          ),
      ],
    ),
  );
}

/// 這段期間賺多少、錢從哪裡來。三項加起來就是總共。
class PerformanceBreakdown extends StatelessWidget {
  const PerformanceBreakdown(this.report, {super.key});

  final PerformanceReport report;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final summary = report.summary, currency = report.currency;
    final converted = report.converted;
    final small = ApType.sub.copyWith(color: p.text2);
    Widget money(num? value, {bool signed = false}) => value == null
        ? const MissingValue()
        : ApMoney(
            value,
            currency: currency,
            sign: signed ? ApSign.always : ApSign.auto,
          );
    return ApCard(
      key: const ValueKey('performance-breakdown'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(trKey('uiInvestPerfBreakdown'), style: ApType.section),
          ),
          const SizedBox(height: 8),
          ProfitMoney(
            summary.totalGain,
            key: const ValueKey('performance-gain'),
            currency: currency,
            style: ApType.amountLarge,
            fit: true,
          ),
          if (converted?.total case final total?)
            MergeSemantics(
              child: Wrap(
                spacing: 6,
                children: [
                  Text(
                    trKey('uiInvestPerfAbout', {
                      'currency': converted!.currency,
                    }),
                    style: ApType.body.copyWith(color: p.text2),
                  ),
                  ApMoney(
                    total,
                    currency: converted.currency,
                    sign: ApSign.always,
                    style: ApType.body.copyWith(color: p.text2),
                  ),
                ],
              ),
            ),
          if (converted != null && !converted.available)
            Text(
              trKey('uiInvestPerfNoFx', {'currency': converted.currency}),
              style: ApType.sub.copyWith(color: p.warn),
            ),
          const SizedBox(height: 6),
          for (final (label, value) in [
            (trKey('uiInvestPerfBookChange'), summary.unrealizedChange),
            (trKey('uiInvestRealized'), summary.realized),
            (trKey('uiInvestPerfDividends'), summary.dividends),
          ])
            PlanFact(
              label,
              ProfitMoney(value, currency: currency, plain: true),
            ),
          MergeSemantics(
            child: Wrap(
              spacing: 6,
              children: [
                Text(trKey('uiInvestPerfFeesIncluded'), style: small),
                DefaultTextStyle.merge(
                  style: small,
                  child: money(summary.feesAndTaxes),
                ),
              ],
            ),
          ),
          Divider(height: 25, color: p.line),
          for (final (label, value) in [
            (trKey('uiInvestPerfStartValue'), money(summary.startValue)),
            (trKey('uiInvestPerfPutIn'), money(summary.contributions)),
            (trKey('uiInvestPerfTookOut'), money(summary.withdrawals)),
            (
              trKey('uiInvestPerfNetFlow'),
              money(summary.netFlow, signed: true),
            ),
            (trKey('uiInvestPerfEndValue'), money(summary.endValue)),
          ])
            PlanFact(label, value),
        ],
      ),
    );
  }
}
