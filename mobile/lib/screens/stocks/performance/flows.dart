import 'package:material_ui/material_ui.dart';

import '../../../l10n.dart';
import '../../../ui/ui.dart';
import '../invest_text.dart';
import '../section_slivers.dart';
import 'report.dart';

/// 放進去和拿出來的每一筆，新的在前。先看六筆，再看全部。
List<Widget> performanceFlows(
  BuildContext context, {
  required Key key,
  required PerformanceReport report,
  required DateTime today,
  required String Function(PerformanceFlow flow) nameOf,
}) => [
  SliverPadding(
    padding: const EdgeInsets.only(top: 8),
    sliver: SliverToBoxAdapter(
      child: SectionHeading(
        trKey('uiInvestPerfFlows'),
        count: trKey('uiInvestRecordCount', {
          'count': formatMoney(report.flows.length),
        }),
      ),
    ),
  ),
  if (report.flows.isEmpty)
    SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverToBoxAdapter(
        child: ApCard(
          child: Text(
            trKey('uiInvestPerfNoFlows'),
            style: ApType.body.copyWith(color: context.ap.text2),
          ),
        ),
      ),
    )
  else
    _Flows(key: key, report: report, today: today, nameOf: nameOf),
];

class _Flows extends StatefulWidget {
  const _Flows({
    super.key,
    required this.report,
    required this.today,
    required this.nameOf,
  });

  final PerformanceReport report;
  final DateTime today;
  final String Function(PerformanceFlow flow) nameOf;

  @override
  State<_Flows> createState() => _FlowsState();
}

class _FlowsState extends State<_Flows> {
  static const _few = 6;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final flows = widget.report.flows;
    final more = flows.length > _few;
    final shown = _all || !more ? flows.length : _few;
    return CardListSliver(
      // 最後一列是「看全部」。清單只建立看得到的列，再多筆也不用分批。
      count: shown + (more ? 1 : 0),
      row: (index) => index == shown
          ? Center(
              child: ApButton.text(
                label: _all
                    ? trKey('uiInvestRecordLess')
                    : trKey('uiInvestRecordAll', {'count': flows.length}),
                onPressed: () => setState(() => _all = !_all),
              ),
            )
          : _row(flows[flows.length - 1 - index]),
    );
  }

  Widget _row(PerformanceFlow flow) {
    final day = DateTime.tryParse(flow.date);
    final kind = trKey(switch (flow.kind) {
      'buy' => 'featuresStocksCommonBuy',
      'sell' => 'featuresStocksCommonSell',
      _ => 'uiInvestRecordDividend',
    });
    return ApRow(
      title: widget.nameOf(flow),
      subtitle:
          '${day == null ? flow.date : shortDay(day, widget.today)}・$kind',
      amount: flow.amount == null
          ? const MissingValue()
          : ApMoney(flow.amount!, currency: widget.report.currency),
      note: Text(trKey(flow.incoming ? 'uiInvestPerfIn' : 'uiInvestPerfOut')),
    );
  }
}
