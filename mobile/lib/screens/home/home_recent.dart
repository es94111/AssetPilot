import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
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

  /// 還在讀的時候是 null。
  final HomeData? data;

  /// 最多幾筆。
  final int count;
  final bool readOnly;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) {
    final data = this.data;
    final past = data != null && !data.current;
    return ApCard.rows(
      header: ApCardHeader(
        padding: homeHeaderPadding,
        title: trKey('uiAppHomeRecent'),
        link: trKey('uiHomeRecentAll'),
        // 看其他月份時，只列那個月的。
        onLink: past
            ? actions.openMonthTransactions
            : actions.openAllTransactions,
      ),
      rows: [
        if (data == null)
          ApSkeleton.rows(count: count)
        else if (data.recent.isEmpty)
          HomeEmptyLine(
            trKey(past ? 'uiHomeRecentEmptyPast' : 'uiHomeRecentEmpty'),
            action: readOnly || past
                ? null
                : trKey('mobileLegacyAddTransaction'),
            onAction: actions.addTransaction,
          )
        else
          for (final row in data.recent.take(count))
            _RecentRow(
              row: row,
              today: data.today,
              onTap: () => actions.openTransaction(row),
            ),
      ],
    );
  }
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
        : txn.catName ?? trKey('uiHomeUncategorized');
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
      amount: ApMoney.flow(txn.amount, flow),
      // 首頁的數字都是台幣，原本的外幣寫在下面。
      note: foreign
          ? Wrap(
              alignment: WrapAlignment.end,
              children: [
                ApMoney.flow(
                  txn.originalAmount,
                  flow,
                  currency: txn.currency,
                  style: ApType.sub,
                  color: context.ap.text2,
                ),
                Text(' · $day'),
              ],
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
    -1 => trKey('uiAppHomeTomorrow'),
    _ =>
      '${day.year == today.year ? '' : '${day.year}/'}${day.month}/${day.day}',
  };
}
