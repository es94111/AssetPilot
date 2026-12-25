import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'account_rules.dart';

/// 信用卡的這一期與上一期：哪天結帳、刷了多少、上一期帳單還了多少。
///
/// 伺服器沒有繳款截止日與最低應繳，寫清楚去哪裡看，不自己推算。
class AccountCardFacts extends StatelessWidget {
  const AccountCardFacts({
    super.key,
    required this.account,
    required this.today,
  });

  final Account account;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final quiet = ApType.sub.copyWith(color: p.text2);
    final days = daysToClose(account, today);
    final spent = account.lastCycleSpending;
    final range = dateRange(
      account.lastCycleStart ?? '',
      account.lastCycleEnd ?? '',
      today,
    );
    final closing = days == null
        ? null
        : MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  monthDay(isoDate(account.cycleEnd)!),
                  style: ApType.amountMid,
                ),
                Text(
                  days == 0
                      ? trKey('uiAppAccCloseTodayShort')
                      : trKey('uiAppAccCloseInShort', {'days': days}),
                  style: quiet,
                ),
              ],
            ),
          );
    final lines = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        _Line(
          name: Text(trKey('uiAppAccSpent'), style: ApType.body),
          value: ApMoney(
            account.cycleSpending ?? 0,
            currency: account.currency,
            style: ApType.amountRow,
          ),
        ),
        if (spent != null)
          _Line(
            name: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(trKey('uiAppAccLastBill'), style: ApType.body),
                if (range.isNotEmpty) Text(range, style: quiet),
              ],
            ),
            value: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                ApMoney(
                  spent,
                  currency: account.currency,
                  style: ApType.amountRow,
                ),
                Text(
                  trKey('uiAppAccPaid', {
                    'amount': moneyWords(
                      account.lastCyclePayment ?? 0,
                      account.currency,
                    ),
                  }),
                  style: quiet,
                ),
              ],
            ),
          ),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface2,
        borderRadius: BorderRadius.circular(ApCorner.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (closing == null)
            lines
          else if (MediaQuery.textScalerOf(context).scale(16) >= 22) ...[
            // 字很大時改成上下排，金額才有位置。
            closing,
            Divider(height: 24, color: p.lineStrong),
            lines,
          ] else
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  closing,
                  VerticalDivider(width: 32, color: p.lineStrong),
                  Expanded(child: lines),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Text(trKey('uiAppAccNoDue'), style: quiet),
        ],
      ),
    );
  }
}

/// 左邊名稱、右邊金額；放不下時金額換到下一行。
class _Line extends StatelessWidget {
  const _Line({required this.name, required this.value});

  final Widget name;
  final Widget value;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 12,
      children: [name, value],
    ),
  );
}
