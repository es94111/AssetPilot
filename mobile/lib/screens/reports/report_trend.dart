import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/charts/charts.dart';
import '../../ui/ui.dart';
import 'report_links.dart';
import 'report_model.dart';
import 'report_source.dart';
import 'report_words.dart';

/// 每日的長條超過這麼多天就太細，改用折線。
const _mostBars = 92;

/// 每天或每月多少。點一根看金額，再點一次看交易。
class ReportTrend extends StatelessWidget {
  const ReportTrend({
    super.key,
    required this.view,
    required this.monthly,
    required this.onMonthly,
    required this.onLonger,
  });

  final ReportView view;
  final bool monthly;
  final ValueChanged<bool> onMonthly;

  /// 看近 6 個月。
  final VoidCallback onLonger;

  bool get _expense => view.kind == ReportKind.expense;

  String _title(String id) =>
      monthly ? monthName(id, view.today) : fullDay(id, view.today);

  void _open(BuildContext context, String id) {
    final range = view.range;
    // 看整個月時，頭尾不能超出選好的期間，點進去的合計才會一樣。
    final first = monthly ? '$id-01' : id;
    final last = monthly ? endOfMonth(first) : id;
    openTransactions(
      context,
      reportFilter(
        view.kind,
        ReportRange(
          first.compareTo(range.from) < 0 ? range.from : first,
          monthly && last.compareTo(range.to) > 0 ? range.to : last,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final points = monthly
        ? monthlyPoints(view.data.monthly, view.range, view.today)
        : dailyPoints(view.data.daily, view.range, view.today);
    final color = _expense ? p.expenseChart : p.income;
    final name = trKey(_expense ? 'uiChartExpense' : 'uiChartIncome');
    final most = biggest(points);
    final one = monthly && points.ids.length == 1;
    return ApCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ApCardHeader(
            padding: const EdgeInsets.fromLTRB(16, 10, 4, 0),
            title: trKey(
              _expense
                  ? (monthly
                        ? 'uiReportsTrendExpenseMonth'
                        : 'uiReportsTrendExpenseDay')
                  : (monthly
                        ? 'uiReportsTrendIncomeMonth'
                        : 'uiReportsTrendIncomeDay'),
            ),
            trailing: SizedBox(
              width:
                  132 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 2),
              child: ApSegmented<bool>(
                options: [
                  (false, trKey('uiReportsGrainDay')),
                  (true, trKey('uiReportsGrainMonth')),
                ],
                value: monthly,
                onChanged: onMonthly,
              ),
            ),
          ),
          if (one)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trKey('uiReportsOneMonth'),
                    style: ApType.body.copyWith(color: p.text2),
                  ),
                  const SizedBox(height: 12),
                  ApButton.outline(
                    label: trKey('uiReportsSeeLonger'),
                    onPressed: onLonger,
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: ValueListenableBuilder(
                valueListenable: amountsHidden,
                builder: (context, hidden, _) =>
                    !monthly && points.ids.length > _mostBars
                    ? ApLine(
                        dates: [
                          for (final id in points.ids) DateTime.parse(id),
                        ],
                        series: [
                          ApLineSeries(
                            name: name,
                            values: points.values,
                            color: color,
                          ),
                        ],
                        style: ApNumberStyle.money(currency: view.currency),
                        fromZero: true,
                        height: 190,
                        hidden: hidden,
                      )
                    : ApBars(
                        labels: [
                          for (final id in points.ids)
                            monthly
                                ? trKey('uiChartMonth', {
                                    'month': int.parse(id.substring(5)),
                                  })
                                : '${dayOf(id).month}/${dayOf(id).day}',
                        ],
                        titles: [for (final id in points.ids) _title(id)],
                        series: [
                          ApBarSeries(
                            name: name,
                            values: points.values,
                            color: color,
                          ),
                        ],
                        style: ApNumberStyle.money(currency: view.currency),
                        summary: trKey(
                          monthly
                              ? 'uiAppReportsTapMonth'
                              : 'uiAppHomeHeatmapHint',
                        ),
                        height: 190,
                        hidden: hidden,
                        onOpen: (index) {
                          if ((points.values[index] ?? 0) > 0) {
                            _open(context, points.ids[index]);
                          }
                        },
                      ),
              ),
            ),
          if (!one && most != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  MergeSemantics(
                    child: Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${trKey('uiReportsMost')} ${_title(most.id)}',
                          style: ApType.body.copyWith(color: p.text2),
                        ),
                        ApMoney(
                          most.amount,
                          currency: view.currency,
                          style: ApType.amountRow,
                        ),
                      ],
                    ),
                  ),
                  ApLink(
                    label: trKey(
                      monthly ? 'uiReportsSeeMonth' : 'uiHomeHeatmapOpen',
                    ),
                    semanticsLabel:
                        '${_title(most.id)}，'
                        '${trKey(monthly ? 'uiReportsSeeMonth' : 'uiHomeHeatmapOpen')}',
                    onTap: () => _open(context, most.id),
                  ),
                ],
              ),
            )
          else
            const SizedBox(height: 12),
        ],
      ),
    );
  }
}
