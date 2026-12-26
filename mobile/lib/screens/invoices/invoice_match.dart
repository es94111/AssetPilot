import 'package:flutter/foundation.dart' show mergeSort;

import '../../models.dart';
import 'invoice_models.dart';

/// 發票兩個月一期，月份用雙數月：115 年 11–12 月是 `11512`，和伺服器同步時用的寫法相同。
String periodOf(String date) {
  final [year, month, ...] = date.split('-').map(int.parse).toList();
  return '${year - 1911}${'${month + month % 2}'.padLeft(2, '0')}';
}

({int year, int from, int to}) periodParts(String period) {
  final cut = period.length - 2;
  final month = int.parse(period.substring(cut));
  return (
    year: int.parse(period.substring(0, cut)),
    from: month - 1,
    to: month,
  );
}

/// 這一期的第一天，YYYY-MM-DD。清單由新到舊，讀到比它早的就可以停。
String periodStart(String period) {
  final (:year, :from, to: _) = periodParts(period);
  return '${year + 1911}-${'$from'.padLeft(2, '0')}-01';
}

/// 從今天這一期往前數 [count] 期。
List<String> recentPeriods(String today, int count) {
  var (:year, from: _, :to) = periodParts(periodOf(today));
  final periods = <String>[];
  while (periods.length < count) {
    periods.add('$year${'$to'.padLeft(2, '0')}');
    to -= 2;
    if (to == 0) {
      to = 12;
      year -= 1;
    }
  }
  return periods;
}

/// 店名、號碼、金額，任一個符合就算。空白分開的每個字都要找得到。
bool matchesSearch(Invoice invoice, String query) {
  final words = query
      .toLowerCase()
      .replaceAllMapped(RegExp(r'(\d),(?=\d)'), (match) => match[1]!)
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty);
  final text = [
    invoice.sellerName,
    invoice.number,
    invoiceNumberText(invoice.number),
    invoice.total,
  ].join(' ').toLowerCase();
  return words.every(text.contains);
}

/// 有多像。
enum MatchTier {
  /// 同一天、金額一樣。
  exact,

  /// 金額一樣，差幾天。
  days,

  /// 同一天，金額不同。
  amount,
}

typedef InvoiceMatch = ({
  Txn expense,
  MatchTier tier,

  /// 記帳比發票晚幾天，負數是早。
  int days,

  /// 記帳比發票多多少，負數是少，可能用了折抵。
  num off,
  bool sameShop,
});

/// 記帳日可能晚幾天：刷卡入帳、事後補記。
const daysBefore = 3;
const daysAfter = 7;

DateTime _utc(String date) => DateTime.parse('${date}T00:00:00Z');

String shiftDate(String date, int days) =>
    _utc(date).add(Duration(days: days)).toIso8601String().substring(0, 10);

final _noise = RegExp(r'[\s\p{P}\p{S}]|股份|有限|公司|分公司|門市|店$', unicode: true);

String _plain(String text) => text.toLowerCase().replaceAll(_noise, '');

/// 這張發票最可能是哪幾筆支出，最像的在前面。只提出理由說得出來的：金額一樣，或同一天而且
/// 金額相差不到三成。已經有發票、外幣、手續費與有小數的支出都不能綁，和伺服器的規則相同。
List<InvoiceMatch> findMatches(Invoice invoice, Iterable<Txn> expenses) {
  final shop = _plain(invoice.sellerName);
  final issued = _utc(invoice.issueDate);
  final found = <InvoiceMatch>[];
  for (final expense in expenses) {
    final amount = expense.amount;
    if (expense.type != 'expense' ||
        expense.currency != 'TWD' ||
        expense.isFxFee ||
        expense.linkedInvoice != null ||
        amount % 1 != 0 ||
        amount <= 0) {
      continue;
    }
    final days = _utc(expense.date).difference(issued).inDays;
    if (days < -daysBefore || days > daysAfter) continue;
    final off = amount - invoice.total;
    final tier = off == 0
        ? days == 0
              ? MatchTier.exact
              : MatchTier.days
        : days == 0 && off.abs() <= invoice.total * .3
        ? MatchTier.amount
        : null;
    if (tier == null) continue;
    final note = _plain(expense.note);
    found.add((
      expense: expense,
      tier: tier,
      days: days,
      off: off,
      sameShop:
          shop.length > 1 &&
          note.length > 1 &&
          (note.contains(shop) || shop.contains(note)),
    ));
  }
  int shopFirst(InvoiceMatch match) => match.sameShop ? 0 : 1;
  // 一樣像的維持原本的順序，`List.sort` 不保證。
  mergeSort(
    found,
    compare: (a, b) => [
      a.tier.index - b.tier.index,
      shopFirst(a) - shopFirst(b),
      a.days.abs() - b.days.abs(),
      a.off.abs().compareTo(b.off.abs()),
    ].firstWhere((order) => order != 0, orElse: () => 0),
  );
  return found;
}

/// 只有一筆最像的才算「最可能」。兩筆一樣像時不能替人決定。
bool standsOut(List<InvoiceMatch> matches) => switch (matches) {
  [] => false,
  [final only] => only.tier != MatchTier.amount || only.sameShop,
  [final first, final second, ...] =>
    first.tier != second.tier
        ? first.tier == MatchTier.exact
        : first.sameShop && !second.sameShop,
};

/// 相鄰的發票依期別分組，順序不變。
List<({String period, List<Invoice> invoices})> groupByPeriod(
  Iterable<Invoice> invoices,
) {
  final groups = <({String period, List<Invoice> invoices})>[];
  for (final invoice in invoices) {
    final period = periodOf(invoice.issueDate);
    if (groups.lastOrNull?.period == period) {
      groups.last.invoices.add(invoice);
    } else {
      groups.add((period: period, invoices: [invoice]));
    }
  }
  return groups;
}

/// 決定好一張之後接著看哪一張：後面的第一張，沒有就回到最前面。
String? nextAfter(List<String> ids, String id) {
  final at = ids.indexOf(id) + 1;
  return at < ids.length
      ? ids[at]
      : ids.where((other) => other != id).firstOrNull;
}
