import 'ledger_clock.dart';
import 'models.dart';

/// 記一筆選帳戶的順序，規則和網頁的 `lib/accountOrder.ts` 相同，兩邊用
/// `shared/design/account-order-cases.json` 同一份例子測試。
///
/// 1. 最近 30 天（含今天）自己記過的支出與收入，用越多次的帳戶越前面。
///    轉帳、手續費、固定收支和未來的都不算，那些不是當下選的。
/// 2. 次數相同或沒有用過的，照傳進來的順序。
/// 3. 證券交割戶一律放最後，用過也一樣。
const accountDays = 30;

/// 每個帳戶在最近 30 天用了幾次。
Map<String, int> countAccountUses(Iterable<Txn> rows, DateTime today) {
  final last = LedgerDate.ymd(today);
  final first = LedgerDate.ymd(
    DateTime(today.year, today.month, today.day - accountDays),
  );
  final uses = <String, int>{};
  for (final row in rows) {
    if (row.accountId.isEmpty ||
        (row.type != 'expense' && row.type != 'income') ||
        row.isFxFee ||
        row.fromRecurring ||
        row.date.compareTo(first) < 0 ||
        row.date.compareTo(last) > 0) {
      continue;
    }
    uses.update(row.accountId, (n) => n + 1, ifAbsent: () => 1);
  }
  return uses;
}

List<Account> orderAccounts(
  Iterable<Account> accounts, [
  Map<String, int> uses = const {},
]) {
  int last(Account a) => a.category == 'securities' ? 1 : 0;
  // Dart 的排序不保證同分時不動，所以把原本的位置也比進去。
  final rows = accounts.indexed.toList()
    ..sort((a, b) {
      final byKind = last(a.$2).compareTo(last(b.$2));
      if (byKind != 0) return byKind;
      final byUse = (uses[b.$2.id] ?? 0).compareTo(uses[a.$2.id] ?? 0);
      return byUse != 0 ? byUse : a.$1.compareTo(b.$1);
    });
  return [for (final (_, account) in rows) account];
}
