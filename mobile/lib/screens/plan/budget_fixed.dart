import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'budget_source.dart';
import 'plan_dates.dart';
import 'plan_form.dart' show PlanNotice;
import 'plan_widgets.dart';
import 'plan_words.dart';

/// 固定支出吃掉多少預算，這個月還有哪幾筆沒扣。算法和網頁的
/// `components/features/budget/Side.tsx` 相同。
class BudgetFixed {
  BudgetFixed(BudgetMonth data) {
    final expenses = [
      for (final item in data.recurring)
        if (item.expense && !item.excludeFromStats && item.isActive) item,
    ];
    any = expenses.isNotEmpty;
    stopped = expenses.where((item) => item.needsAttention).length;
    monthly = expenses
        .where((item) => !item.needsAttention)
        .fold<num>(0, (sum, item) => sum + item.monthly)
        .round();
    final end = DateTime(data.month.year, data.month.month + 1, 0);
    ahead = [
      for (final item in expenses)
        for (final date in item.dueBetween(data.month, end))
          (
            name: recurringName(item, data.categories[item.categoryId]),
            date: date,
            amount: item.charge,
          ),
    ]..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        return byDate != 0 ? byDate : b.amount.compareTo(a.amount);
      });
  }

  /// 有沒有會計入統計的固定支出。
  late final bool any;

  /// 停住、不會自動記帳的有幾筆。
  late final int stopped;

  /// 換算成一個月平均多少。
  late final num monthly;

  /// 這個月還沒扣的，依日期排。
  late final List<({String name, DateTime date, num amount})> ahead;
}

/// 預算頁的「固定支出」。過去的月份、沒有固定支出時不用出現。
class BudgetFixedCard extends StatelessWidget {
  const BudgetFixedCard({
    super.key,
    required this.fixed,
    required this.budget,
    required this.today,
    required this.onOpen,
  });

  final BudgetFixed fixed;

  /// 總預算，沒有設是 0。
  final num budget;
  final DateTime today;

  /// 到固定收支那一頁。
  final VoidCallback onOpen;

  static const _shown = 4;

  String _share() {
    final monthly = fixed.monthly;
    final amount = planMoney(monthly);
    if (budget <= 0) return trKey('uiBudgetFixedMonthly', {'amount': amount});
    return monthly > budget
        ? trKey('uiBudgetFixedOver', {
            'amount': amount,
            'over': planMoney(monthly - budget),
          })
        : trKey('uiBudgetFixedShare', {
            'amount': amount,
            'percent': (monthly / budget * 100).round(),
          });
  }

  @override
  Widget build(BuildContext context) {
    final quiet = ApType.body.copyWith(color: context.ap.text2);
    final rest = fixed.ahead.skip(_shown);
    return ApCard.rows(
      dividerInset: 16,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ApCardHeader(
            title: trKey('uiBudgetFixedTitle'),
            link: trKey('uiShellTabsRecurring'),
            onLink: onOpen,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PlanText(_share, style: quiet),
                if (fixed.stopped > 0) ...[
                  const SizedBox(height: 4),
                  PlanNotice(
                    trKey('uiBudgetFixedStopped', {'count': fixed.stopped}),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      rows: [
        if (fixed.ahead.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Text(trKey('uiBudgetFixedAllPaid'), style: ApType.body),
          ),
        for (final item in fixed.ahead.take(_shown))
          ApRow(
            title: item.name,
            subtitle:
                '${planAway(item.date, today)}・${planSoon(item.date, today)}',
            amount: ApMoney.flow(item.amount, ApFlow.expense),
          ),
        if (rest.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: PlanText(
              () => trKey('uiBudgetFixedMore', {
                'count': rest.length,
                'amount': planMoney(
                  rest.fold<num>(0, (sum, item) => sum + item.amount),
                ),
              }),
              style: ApType.sub.copyWith(color: context.ap.text2),
            ),
          ),
      ],
    );
  }
}
