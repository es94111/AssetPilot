import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'account_rules.dart';
import 'repay_form.dart';
import 'repay_parts.dart';
import 'repay_saver.dart';

/// 記好之後，寫出伺服器實際分到每張卡的金額。
class RepayResult extends StatelessWidget {
  const RepayResult({super.key, required this.done});

  final RepayDone done;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final order = done.order;
    return ApScaffold(
      title: trKey('uiAppAccRepayDone'),
      actions: const [ApHideAmountsButton()],
      bottom: ApButton(
        label: trKey('uiAppAccDone'),
        large: true,
        onPressed: () => Navigator.pop(context, true),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trKey('uiAppAccRepayDoneFrom', {
                          'date': monthDay(order.date),
                          'name': order.payerName,
                        }),
                        style: ApType.body.copyWith(color: p.text2),
                      ),
                      ApMoney.hero(order.total, currency: order.currency),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                ApCard.rows(rows: [for (final line in done.lines) _line(line)]),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                  child: Text(
                    trKey('uiAppAccOnlyRecord'),
                    style: ApType.sub.copyWith(color: p.text2),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _line(RepayLine line) {
    final balance = line.balance;
    return ApRow(
      leading: const AccountBadge('credit_card'),
      title: line.name,
      subtitle: shareWords(
        RepayShare(
          id: '',
          name: line.name,
          currency: line.currency,
          amount: line.amount,
          cardAmount: line.cardAmount,
          left: 0,
        ),
        done.order.currency,
      ),
      amount: balance == null
          ? null
          : ApMoney(balance.abs(), currency: line.currency),
      note: balance == null
          ? null
          : Text(
              trKey(
                balance > 0
                    ? 'uiAppAccPrepaid'
                    : balance == 0
                    ? 'uiAppAccWillClear'
                    : 'uiAppAccOwed',
              ),
            ),
    );
  }
}
