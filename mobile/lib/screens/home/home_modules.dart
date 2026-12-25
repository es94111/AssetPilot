import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/charts/chart_parts.dart' show ApSwatch;
import '../../ui/charts/charts.dart';
import '../../ui/charts/segments.dart' show topSegments;
import '../../ui/ui.dart';
import '../transactions_screen.dart' show CashFlowType;
import 'home_actions.dart';
import 'home_cards.dart';
import 'home_data.dart';

/// 最近交易。不分日期，今天、昨天寫在金額下面。
class HomeRecent extends StatelessWidget {
  const HomeRecent({
    super.key,
    required this.data,
    required this.count,
    required this.readOnly,
    required this.actions,
  });

  final HomeData data;

  /// 最多幾筆。
  final int count;
  final bool readOnly;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) => ApCard.rows(
    header: ApCardHeader(
      padding: homeHeaderPadding,
      title: trKey('uiAppHomeRecent'),
      link: data.recent.isEmpty ? null : trKey('uiHomeRecentAll'),
      onLink: actions.openAllTransactions,
    ),
    rows: [
      if (data.recent.isEmpty)
        HomeEmptyLine(
          trKey('uiAppHomeRecentEmpty'),
          action: readOnly ? null : trKey('mobileLegacyAddTransaction'),
          onAction: actions.addTransaction,
        ),
      for (final row in data.recent.take(count))
        _RecentRow(
          row: row,
          today: data.today,
          onTap: () => actions.openTransaction(row),
        ),
    ],
  );
}

class _RecentRow extends StatelessWidget {
  const _RecentRow({
    required this.row,
    required this.today,
    required this.onTap,
  });

  final HomeTxn row;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final txn = row.txn;
    final transfer = txn.type.startsWith('transfer');
    final income = txn.type == 'income';
    final category = transfer
        ? trKey('featuresTransactionsTransfer')
        : txn.catName ?? trKey('dashboardUncategorized');
    final note = txn.note.trim();
    final foreign = txn.currency != 'TWD' && txn.hasRecordedOriginalAmount;
    final flow = transfer
        ? ApFlow.transfer
        : income
        ? ApFlow.income
        : ApFlow.expense;
    final day = homeDay(txn.date, today);
    return ApRow(
      leading: transfer
          ? const ApIconBadge(icon: ApIcons.arrowLeftRight)
          : ApCategoryBadge(
              name: category,
              parent: row.parent,
              color: row.color,
              kind: income ? 'income' : 'expense',
            ),
      title: note.isEmpty ? category : note,
      // 沒寫備註時主行已經是分類，次行就不重複。
      subtitle: [
        if (note.isNotEmpty) category,
        if (row.account.isNotEmpty) row.account,
      ].join(' · '),
      amount: ApMoney.flow(
        foreign ? txn.originalAmount : txn.amount,
        flow,
        currency: foreign ? txn.currency : 'TWD',
      ),
      note: foreign
          ? Wrap(
              alignment: WrapAlignment.end,
              children: [ApMoney(txn.amount, symbol: true), Text(' · $day')],
            )
          : Text(day),
      onTap: onTap,
    );
  }
}

/// 今天、昨天，其他寫 `12/8`，不同年加上年份。
String homeDay(String date, DateTime today) {
  final day = DateTime.tryParse(date);
  if (day == null) return date;
  final gap = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  return switch (gap) {
    0 => trKey('featuresCalendarToday'),
    1 => trKey('uiAppYesterday'),
    _ =>
      '${day.year == today.year ? '' : '${day.year}/'}${day.month}/${day.day}',
  };
}

/// 花在哪裡：前 5 名加其他，和上月同期比。可以換成看收入。
class HomeSpending extends StatefulWidget {
  const HomeSpending({
    super.key,
    required this.data,
    required this.hidden,
    required this.actions,
  });

  final HomeData data;
  final bool hidden;
  final HomeActions actions;

  @override
  State<HomeSpending> createState() => _HomeSpendingState();
}

class _HomeSpendingState extends State<HomeSpending> {
  bool _income = false;

  /// 「其他 3 類」有沒有打開。
  bool _others = false;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final data = widget.data;
    final income = _income && data.incomeCategories.isNotEmpty;
    final list = income ? data.incomeCategories : data.expenseCategories;
    final items = [
      for (final c in list)
        ApSegment(
          id: c.id,
          name: c.name.isEmpty ? trKey('dashboardUncategorized') : c.name,
          value: c.amount,
          color: categoryStyle(
            name: c.name,
            color: c.color,
            kind: income ? 'income' : 'expense',
          ).color(p),
        ),
    ];
    final top = topSegments(items, p);
    final named = {for (final s in top) ?s.id};
    final rest = [
      for (final c in list)
        if (!named.contains(c.id) && c.amount > 0) c,
    ]..sort((a, b) => b.amount.compareTo(a.amount));
    final total = income ? data.income : data.expense;
    // 沒有上個月的紀錄就不比，不然每一類都是「多」。
    final compared = data.hasPrevious;

    return ApCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ApCardHeader(
            padding: homeHeaderPadding,
            title: trKey('uiAppHomeSpending'),
            link: trKey('uiAppReports'),
            onLink: widget.actions.openReports,
          ),
          if (data.incomeCategories.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: ApSegmented<bool>(
                options: [
                  (false, trKey('featuresCommonExpense')),
                  (true, trKey('featuresCommonIncome')),
                ],
                value: income,
                onChanged: (value) => setState(() {
                  _income = value;
                  _others = false;
                }),
              ),
            ),
          if (top.isEmpty)
            HomeEmptyLine(
              trKey(income ? 'uiAppHomeIncomeEmpty' : 'uiAppHomeSpendingEmpty'),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_conclusion(income: income) case final text?)
                    Text(
                      text,
                      style: ApType.row.copyWith(fontWeight: FontWeight.w600),
                    ),
                  Text(
                    '${trKey('uiChartTotal')} ${_money(total)}',
                    style: ApType.body.copyWith(color: p.text2),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ExcludeSemantics(
                child: ApSegments(
                  items: items,
                  hidden: widget.hidden,
                  showList: false,
                ),
              ),
            ),
            const SizedBox(height: 4),
            for (final s in top) ...[
              _CategoryRow(
                segment: s,
                previous: !compared
                    ? null
                    : s.id == null
                    ? rest.fold<num>(0, (sum, c) => sum + c.previous)
                    : list.firstWhere((c) => c.id == s.id).previous,
                change: _change,
                open: s.id == null ? _others : null,
                onTap: s.id == null
                    ? () => setState(() => _others = !_others)
                    : () => _open(list.firstWhere((c) => c.id == s.id), income),
              ),
              if (s.id == null && _others)
                for (final c in rest)
                  _CategoryRow(
                    segment: ApSegment(
                      id: c.id,
                      name: c.name.isEmpty
                          ? trKey('dashboardUncategorized')
                          : c.name,
                      value: c.amount,
                      color: s.color,
                    ),
                    inside: true,
                    previous: compared ? c.previous : null,
                    change: _change,
                    onTap: () => _open(c, income),
                  ),
            ],
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  String _money(num v) => widget.hidden ? hiddenAmount : formatMoney(v);

  /// 「比上月同期多花 2,963」，說法和算法與網頁相同。上個月沒有紀錄時不比。
  String? _conclusion({required bool income}) {
    final data = widget.data;
    final before = income ? data.previousIncome : data.previousExpense;
    if (before == null || !data.hasPrevious) return null;
    // 日期在今天以後的支出不算，才是同一段期間。
    final now = income ? data.income : data.expense - data.expenseAfterToday;
    final diff = now - before;
    if (diff.round() == 0) {
      return trKey(
        data.current ? 'uiHomeSpendingEqualSame' : 'uiHomeSpendingEqualLast',
      );
    }
    final key = switch ((income, data.current, diff > 0)) {
      (false, true, true) => 'uiHomeSpendingExpenseMoreSame',
      (false, true, false) => 'uiHomeSpendingExpenseLessSame',
      (false, false, true) => 'uiHomeSpendingExpenseMoreLast',
      (false, false, false) => 'uiHomeSpendingExpenseLessLast',
      (true, true, true) => 'uiHomeSpendingIncomeMoreSame',
      (true, true, false) => 'uiHomeSpendingIncomeLessSame',
      (true, false, true) => 'uiHomeSpendingIncomeMoreLast',
      (true, false, false) => 'uiHomeSpendingIncomeLessLast',
    };
    return trKey(key, {'amount': _money(diff.abs())});
  }

  void _open(HomeCategory category, bool income) => income
      ? widget.actions.openCashFlow(CashFlowType.income)
      : widget.actions.openCategory(category);

  String _change(num diff) => trKey(
    diff.round() == 0
        ? 'uiAppHomeRowSame'
        : diff > 0
        ? 'uiAppHomeRowMore'
        : 'uiAppHomeRowLess',
    {'amount': _money(diff.abs())},
  );
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.segment,
    required this.previous,
    required this.change,
    required this.onTap,
    this.open,
    this.inside = false,
  });

  final ApSegment segment;

  /// 「其他 3 類」打開了沒有；一般的分類是 null。
  final bool? open;

  /// 「其他」裡面的一類：往內縮，不再畫色塊。
  final bool inside;

  /// 上月同期。沒有上個月可比時是 null。
  final num? previous;
  final String Function(num diff) change;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final stacked = MediaQuery.textScalerOf(context).scale(16) >= 22;
    final name = open == null
        ? Text(segment.name, style: ApType.row)
        : Row(
            children: [
              Flexible(child: Text(segment.name, style: ApType.row)),
              const SizedBox(width: 4),
              Icon(
                open! ? ApIcons.chevronUp : ApIcons.chevronDown,
                size: 18,
                color: context.ap.text2,
              ),
            ],
          );
    final numbers = [
      if (previous != null)
        Text(
          change(segment.value - previous!),
          style: ApType.sub.copyWith(color: context.ap.text2),
        ),
      ApMoney(segment.value, style: ApType.amountRow),
    ];
    return MergeSemantics(
      child: Semantics(
        button: true,
        expanded: open,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: ApLayout.touch),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                if (inside)
                  const SizedBox(width: 24)
                else ...[
                  ApSwatch(color: segment.color),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: stacked
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            name,
                            Wrap(
                              alignment: WrapAlignment.end,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 12,
                              children: numbers,
                            ),
                          ],
                        )
                      : name,
                ),
                if (!stacked)
                  for (final number in numbers) ...[
                    const SizedBox(width: 12),
                    number,
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 接下來 7 天要付的錢。
class HomeUpcomingCard extends StatelessWidget {
  const HomeUpcomingCard({
    super.key,
    required this.data,
    required this.hidden,
    required this.actions,
  });

  final HomeData data;
  final bool hidden;
  final HomeActions actions;

  String _money(num v) => hidden ? hiddenAmount : formatMoney(v);

  @override
  Widget build(BuildContext context) {
    final upcoming = data.upcoming;
    final title = trKey('uiAppHomeUpcoming', {'days': upcoming.days});
    if (upcoming.items.isEmpty) {
      return ApCard.rows(
        header: ApCardHeader(
          padding: homeHeaderPadding,
          title: title,
          link: trKey('navRecurring'),
          onLink: actions.openRecurring,
        ),
        rows: [
          HomeEmptyLine(
            trKey('uiAppHomeUpcomingEmpty', {'days': upcoming.days}),
          ),
        ],
      );
    }
    final sums = [
      if (upcoming.expense > 0)
        trKey('uiHomeUpcomingOut', {'amount': _money(upcoming.expense)}),
      if (upcoming.income > 0)
        trKey('uiHomeUpcomingIn', {'amount': _money(upcoming.income)}),
    ];
    return ApTicketStack(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ApCardHeader(
            title: title,
            padding: homeHeaderPadding,
            link: trKey('navRecurring'),
            onLink: actions.openRecurring,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Text(
              [
                trKey('uiHomeUpcomingCount', {'count': upcoming.items.length}),
                ...sums,
              ].join('，'),
              style: ApType.sub.copyWith(color: context.ap.text2),
            ),
          ),
        ],
      ),
      tickets: [
        for (final item in upcoming.items)
          ApTicket(
            date: item.date,
            title: item.title,
            subtitle: [
              switch (item.daysAway) {
                0 => trKey('featuresCalendarToday'),
                1 => trKey('uiAppHomeTomorrow'),
                final days => trKey('uiAppHomeInDays', {'days': days}),
              },
              if (item.account.isNotEmpty) item.account,
            ].join(' · '),
            amount: ApMoney.flow(
              item.amount,
              item.income ? ApFlow.income : ApFlow.expense,
            ),
            onTap: actions.openRecurring,
          ),
      ],
    );
  }
}

/// 每日消費。
class HomeHeatmap extends StatelessWidget {
  const HomeHeatmap({
    super.key,
    required this.data,
    required this.hidden,
    required this.actions,
  });

  final HomeData data;
  final bool hidden;
  final HomeActions actions;

  /// 合計、幾天有花錢，再說怎麼看那一天。
  String _summary() {
    final spent = data.daily.where((v) => v > 0).length;
    final total = data.daily.fold<num>(0, (sum, v) => sum + v);
    return '${trKey('uiChartTotal')} ${formatMoney(total)} · '
        '${trKey('uiChartSpentDays', {'count': spent})}\n'
        '${trKey('uiAppHomeHeatmapHint')}';
  }

  @override
  Widget build(BuildContext context) => ApCard(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ApCardHeader(
          padding: homeHeaderPadding,
          title: trKey('uiAppHomeHeatmap'),
          link: trKey('uiHomeHeatmapCalendar'),
          onLink: actions.openCalendar,
        ),
        // 一塊錢都沒花就不畫一整片空格子。
        if (!data.daily.any((v) => v > 0))
          HomeEmptyLine(trKey('uiAppHomeSpendingEmpty'))
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ApHeatmap(
              summary: _summary(),
              year: data.month.year,
              month: data.month.month,
              daily: data.daily,
              today: data.current ? data.today.day : null,
              hidden: hidden,
              onOpenDay: actions.openDay,
            ),
          ),
      ],
    ),
  );
}
