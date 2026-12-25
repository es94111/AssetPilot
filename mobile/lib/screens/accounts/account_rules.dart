import 'package:material_ui/material_ui.dart';

import '../../generated/account_kinds.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'account_arrangement.dart';

/// 清單的分組。停用的信用卡不分種類，收在最後；哪一種在哪一組，和網頁用同一份
/// `shared/design/account-kinds.json`。
enum AccountGroup { cash, card, securities, other, disabled }

/// 畫面的順序。
final accountGroupOrder = [for (final id in accountGroupIds) _groupOf(id)];

AccountGroup _groupOf(String id) => switch (id) {
  'cash' => AccountGroup.cash,
  'cards' => AccountGroup.card,
  'securities' => AccountGroup.securities,
  'inactive' => AccountGroup.disabled,
  _ => AccountGroup.other,
};

AccountGroup accountGroup(Account account) =>
    account.isCard && !account.isActive
    ? AccountGroup.disabled
    : _groupOf(accountKindOf(account.category).group);

String accountGroupName(AccountGroup group) => trKey(switch (group) {
  AccountGroup.cash => 'uiAppAccGroupCash',
  AccountGroup.card => 'uiAppAccGroupCard',
  AccountGroup.securities => 'uiAppAccGroupSecurities',
  AccountGroup.other => 'uiAppAccGroupOther',
  AccountGroup.disabled => 'uiAppAccGroupDisabled',
});

/// 有帳戶的分組，組內照使用者選的順序。
Map<AccountGroup, List<Account>> groupAccounts(
  Iterable<Account> accounts, [
  AccountArrangement arrangement = const AccountArrangement(),
]) {
  final sorted = sortAccounts(accounts, arrangement);
  return {
    for (final group in accountGroupOrder)
      if (sorted.where((a) => accountGroup(a) == group).toList() case final list
          when list.isNotEmpty)
        group: list,
  };
}

/// 一組帳戶的台幣合計，只算計入總資產、又有匯率的。
///
/// 信用卡只加欠款，多繳的算在現金那邊，和總資產的算法相同。
num groupTotal(Iterable<Account> accounts, Iterable<String>? missingRates) {
  final counted = accounts.where(
    (a) => !a.excludeFromTotal && !a.lacksRate(missingRates),
  );
  return round2(
    counted.fold<num>(
      0,
      (sum, a) =>
          a.isCard && a.twdAccumulated > 0 ? sum : sum + a.twdAccumulated,
    ),
  );
}

/// 「現金與銀行」的數字裡，不在同名那一組的部分：證券帳戶、其他帳戶的現金，
/// 和信用卡多繳的錢。寫出來，上面的數字和下面的小計才對得起來。
({num securities, num other, num prepaid}) cashElsewhere(
  Iterable<Account> accounts,
  Iterable<String>? missingRates,
) {
  num securities = 0, other = 0, prepaid = 0;
  for (final account in accounts) {
    if (account.excludeFromTotal || account.lacksRate(missingRates)) continue;
    final value = account.twdAccumulated;
    if (account.isCard) {
      if (value > 0) prepaid += value;
    } else if (accountGroup(account) == AccountGroup.securities) {
      securities += value;
    } else if (accountGroup(account) == AccountGroup.other) {
      other += value;
    }
  }
  return (
    securities: round2(securities),
    other: round2(other),
    prepaid: round2(prepaid),
  );
}

/// 上一期帳單還差多少，帳戶幣別。沒有設定結帳日時是 null。
num? lastBillLeft(Account card) {
  final spent = card.lastCycleSpending;
  if (spent == null) return null;
  final left = round2(spent - (card.lastCyclePayment ?? 0));
  return left < 0 ? 0 : left;
}

/// 金額最多算到小數第二位，去掉 0.1 + 0.2 這類的零頭。
num round2(num value) => (value * 100).round() / 100;

/// 新增帳戶時可以選的種類，照共用的順序。
final accountCategories = [for (final kind in accountKinds) kind.id];

String accountTypeName(String category) => trKey(switch (category) {
  'bank' => 'featuresAccountsTypeLabelsBank',
  'credit_card' => 'featuresAccountsTypeLabelsCredit_card',
  'cash' => 'featuresAccountsTypeLabelsCash',
  'virtual_wallet' => 'featuresAccountsTypeLabelsVirtual_wallet',
  'securities' => 'featuresAccountsTypeLabelsSecurities',
  _ => 'featuresAccountsTypeLabelsOther',
});

/// 帳戶種類的圖示方塊，圖示與顏色和網頁相同。旁邊一定要有文字。
class AccountBadge extends StatelessWidget {
  const AccountBadge(this.category, {super.key, this.small = false});

  final String category;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final kind = accountKindOf(category);
    return ApIconBadge(
      icon: kind.icon,
      color: kind.color(context.ap),
      small: small,
    );
  }
}

extension AccountFacts on Account {
  bool get isCard => category == 'credit_card';
  bool get isBank => category == 'bank';
  bool get isForeign => currency.toUpperCase() != 'TWD';

  /// 信用卡欠多少，正數。預繳時是負數。
  num get owed => -balance;

  /// 沒有匯率時，伺服器把 1 塊外幣當成 1 塊台幣，換算出來的數字不能用。
  ///
  /// [missing] 是總資產說沒有匯率的幣別，不看不計入的帳戶；還沒讀到時是 null。
  /// 這兩種情況只能看換算後的數字是不是和原幣一樣。
  bool lacksRate(Iterable<String>? missing) {
    if (!isForeign || balance == 0) return false;
    if (missing != null) {
      if (missing.any((c) => c.toUpperCase() == currency.toUpperCase())) {
        return true;
      }
      if (!excludeFromTotal) return false;
    }
    return twdAccumulated == balance;
  }
}

DateTime? isoDate(String? text) =>
    text == null || text.isEmpty ? null : DateTime.tryParse(text);

/// `1/5`
String monthDay(DateTime date) => '${date.month}/${date.day}';

/// `11/6–12/5`。結束那天在 [today] 以前的年份時加上年。
String dateRange(String start, String end, DateTime today) {
  final (from, to) = (isoDate(start), isoDate(end));
  if (from == null || to == null) return '';
  final year = to.year < today.year ? '${to.year}/' : '';
  return '${monthDay(from)}–$year${monthDay(to)}';
}

/// 這一期還有幾天結帳。結帳日當天是 0；沒有結帳日，或資料是上一期的時候是 null。
int? daysToClose(Account card, DateTime today) {
  final end = isoDate(card.cycleEnd);
  if (end == null) return null;
  // 用 UTC 算天數，夏令時間換日的那天才不會少一天。
  final days = DateTime.utc(
    end.year,
    end.month,
    end.day,
  ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  return days < 0 ? null : days;
}

/// 「1/5 結帳，還有 12 天」。沒有設定，或資料是上一期的時候是 null。
String? closingText(Account card, DateTime today) {
  final days = daysToClose(card, today);
  if (days == null) return null;
  return switch (days) {
    0 => trKey('uiAppAccCloseToday', {'date': monthDay(today)}),
    _ => trKey('uiAppAccCloseIn', {
      'date': monthDay(isoDate(card.cycleEnd)!),
      'days': days,
    }),
  };
}

/// 寫在句子裡的金額，隱藏金額時一樣要藏起來。
String moneyWords(num value, String currency) =>
    amountsHidden.value ? hiddenAmount : formatMoney(value, currency: currency);
