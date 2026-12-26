import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../l10n.dart';
import '../../../ui/ui.dart';
import '../../reports/custom_range.dart';
import '../stock_chart.dart' show RangePicker;
import 'report.dart';
import 'source.dart';

/// 台股或美股、看多久。自訂的日期從面板選。
class PerformanceFilters extends StatelessWidget {
  const PerformanceFilters({
    super.key,
    required this.source,
    required this.wide,
  });

  final PerformanceSource source;
  final bool wide;

  Future<void> _pick(BuildContext context, PerformancePeriod period) async {
    if (period != PerformancePeriod.custom) {
      return source.show(period: period);
    }
    final range = await pickCustomRange(
      context,
      title: trKey('uiInvestPerfCustomTitle'),
      hint: trKey('uiInvestPerfCustomHint'),
      doneLabel: trKey('uiInvestPerfApply'),
      initial: source.range,
      today: source.today,
      last: source.today,
      check: (range) => switch (checkRange(range)) {
        RangeProblem.reversed => trKey('uiInvestPerfErrorReversed'),
        RangeProblem.long => trKey('uiInvestPerfErrorLong'),
        null => null,
      },
    );
    if (range != null) source.show(period: period, range: range);
  }

  @override
  Widget build(BuildContext context) {
    final market = Semantics(
      container: true,
      label: trKey('featuresStocksPerformanceFilterMarket'),
      child: ApSegmented<String>(
        options: [
          ('TW', trKey('featuresStocksCommonMarketTaiwan')),
          ('US', trKey('featuresStocksCommonMarketUs')),
        ],
        value: source.market,
        onChanged: (market) => source.show(market: market),
      ),
    );
    final period = RangePicker<PerformancePeriod>(
      values: PerformancePeriod.values,
      name: periodShort,
      value: source.period,
      onChanged: (period) => unawaited(_pick(context, period)),
    );
    if (wide) {
      return Row(
        children: [
          SizedBox(width: 220, child: market),
          const SizedBox(width: 20),
          Expanded(child: period),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [market, const SizedBox(height: 4), period],
    );
  }
}

String periodShort(PerformancePeriod period) => switch (period) {
  PerformancePeriod.m1 => trKey('uiInvestPerfPeriod1m'),
  PerformancePeriod.m3 => trKey('uiInvestPerfPeriod3m'),
  PerformancePeriod.m6 => trKey('uiInvestPerfPeriod6m'),
  PerformancePeriod.ytd => trKey('uiInvestPerfPeriodYtd'),
  PerformancePeriod.y1 => trKey('uiInvestPerfPeriod1y'),
  PerformancePeriod.y3 => trKey('uiInvestPerfPeriod3y'),
  PerformancePeriod.custom => trKey('uiInvestPerfCustom'),
};

/// 句子裡的期間：「近 1 年」。自訂的期間另外寫日期。
String periodLong(PerformancePeriod period) => switch (period) {
  PerformancePeriod.m1 => trKey('uiInvestPerfLong1m'),
  PerformancePeriod.m3 => trKey('uiInvestPerfLong3m'),
  PerformancePeriod.m6 => trKey('uiInvestPerfLong6m'),
  PerformancePeriod.ytd => trKey('uiInvestPerfLongYtd'),
  PerformancePeriod.y1 => trKey('uiInvestPerfLong1y'),
  PerformancePeriod.y3 => trKey('uiInvestPerfLong3y'),
  PerformancePeriod.custom => trKey('uiInvestPerfCustom'),
};
