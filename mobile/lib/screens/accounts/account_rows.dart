import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'account_rules.dart';

/// 清單的一列。名稱與餘額各出現一次，其他的寫在下面的小字。
class AccountRow extends StatelessWidget {
  const AccountRow({
    super.key,
    required this.account,
    required this.today,
    required this.missingRates,
    required this.canWrite,
    required this.onTap,
    this.current = false,
  });

  final Account account;
  final DateTime today;
  final List<String>? missingRates;

  /// 檢視者不能設定結帳日，不叫他去設定。
  final bool canWrite;
  final VoidCallback onTap;

  /// 平板右邊正在看的那一個。
  final bool current;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Semantics(
      selected: current,
      child: ColoredBox(
        color: current ? p.accentSoft : p.surface,
        child: ApRow(
          leading: AccountBadge(account.category),
          title: account.name,
          subtitle: _subtitle(),
          amount: ApMoney(
            account.isCard ? account.balance.abs() : account.balance,
            currency: account.currency,
          ),
          note: _note(context),
          onTap: onTap,
        ),
      ),
    );
  }

  String _subtitle() {
    final excluded = account.excludeFromTotal
        ? ' · ${trKey('uiAppAccExcluded')}'
        : '';
    if (!account.isCard) return accountTypeName(account.category) + excluded;
    if (account.statementClosingDay == null) {
      return trKey(
            canWrite && account.isActive
                ? 'uiAppAccClosingUnset'
                : 'uiAppAccNoClosing',
          ) +
          excluded;
    }
    return [
      ?closingText(account, today),
      trKey('uiAppAccCycleSpent', {
            'amount': moneyWords(account.cycleSpending ?? 0, account.currency),
          }) +
          excluded,
    ].join('\n');
  }

  Widget? _note(BuildContext context) {
    final lines = [
      if (account.isCard) Text(debtLabel(account)),
      if (account.isForeign)
        account.lacksRate(missingRates)
            ? Text(
                trKey('uiAppAccNoRateShort'),
                style: TextStyle(color: context.ap.warn),
              )
            : AboutTwd(
                account.isCard
                    ? account.twdAccumulated.abs()
                    : account.twdAccumulated,
              ),
    ];
    return lines.isEmpty
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: lines,
          );
  }
}

/// 信用卡的金額是什麼：欠款、預繳，或是都繳清了。
String debtLabel(Account card) => trKey(
  card.balance < 0
      ? 'uiAppAccOwed'
      : card.balance > 0
      ? 'uiAppAccPrepaid'
      : 'uiAppAccNoDebt',
);

/// 「約當台幣 2,640」。
class AboutTwd extends StatelessWidget {
  const AboutTwd(this.amount, {super.key, this.style, this.rate});

  final num amount;
  final TextStyle? style;

  /// 後面的「（1 USD = 31.42）」。
  final String? rate;

  @override
  Widget build(BuildContext context) => DefaultTextStyle.merge(
    style: style,
    child: Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(trKey('uiAppAccInTwd')),
        ApMoney(amount),
        if (rate case final rate?) Text(rate),
      ],
    ),
  );
}
