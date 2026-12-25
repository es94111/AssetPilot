import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show planMoney;
import 'calendar_model.dart';

/// 一句話：到今天花了多少、收入多少，接下來還排了多少。預計的和已經發生的分開寫。
class CalendarSummary extends StatelessWidget {
  const CalendarSummary({
    super.key,
    required this.totals,
    required this.name,
    required this.future,
  });

  final CalendarTotals totals;

  /// 「本月」「12 月」「12/21–12/27」。
  final String name;

  /// 整段都還沒到。
  final bool future;

  /// 一句是幾段文字，金額用粗體。
  List<List<({String text, bool strong})>> _lines() {
    ({String text, bool strong}) plain(String text) =>
        (text: text, strong: false);
    ({String text, bool strong}) money(num value) =>
        (text: ' ${planMoney(value)}', strong: true);
    List<({String text, bool strong})> ahead(
      String text,
      CalendarAhead ahead,
    ) => [
      plain(text),
      if (ahead.amount > 0) ...[
        plain(trKey('uiCalendarPlanned')),
        money(ahead.amount),
      ],
      if (ahead.foreign > 0)
        plain(trKey('uiCalendarForeign', {'count': ahead.foreign})),
    ];
    final (:expense, :income, ahead: out, aheadIncome: into, due: _) = totals;
    return [
      if (!future)
        if (expense > 0 || income > 0)
          [
            plain('$name${trKey('uiCalendarSpent')}'),
            money(expense),
            if (income > 0) ...[
              plain(trKey('uiCalendarEarned')),
              money(income),
            ],
          ]
        else
          [
            plain(trKey('uiCalendarNothing', {'name': name})),
          ],
      if (out.count > 0)
        ahead(
          trKey(future ? 'uiCalendarFutureExpense' : 'uiCalendarAheadExpense', {
            'count': out.count,
          }),
          out,
        ),
      if (into.count > 0)
        ahead(
          trKey(future ? 'uiCalendarFutureIncome' : 'uiCalendarAheadIncome', {
            'count': into.count,
          }),
          into,
        ),
      if (future && out.count == 0 && into.count == 0)
        [plain(trKey('uiCalendarNothingAhead'))],
    ];
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: amountsHidden,
    builder: (context, hidden, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        for (final (index, line) in _lines().indexed)
          Text.rich(
            TextSpan(
              children: [
                for (final part in line)
                  TextSpan(
                    text: part.text,
                    semanticsLabel: hidden && part.strong
                        ? trKey('uiAppAmountHidden')
                        : null,
                    style: part.strong
                        ? const TextStyle(fontWeight: FontWeight.w700)
                        : null,
                  ),
              ],
            ),
            style: index == 0
                ? ApType.row
                : ApType.body.copyWith(color: context.ap.text2),
          ),
        if (totals.due > 0)
          Text(
            trKey('uiCalendarDue', {'count': totals.due}),
            style: ApType.body.copyWith(color: context.ap.warn),
          ),
      ],
    ),
  );
}
