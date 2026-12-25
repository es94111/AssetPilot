import 'package:flutter/foundation.dart';

import '../../credit_card_repayment_allocation.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../add/amount_expression.dart' show currencyDecimals;
import '../add/amount_input.dart';
import 'account_rules.dart';
import 'repay_plan.dart';

/// 一張卡這次還多少、還完剩多少。
class RepayShare {
  const RepayShare({
    required this.id,
    required this.name,
    required this.currency,
    required this.amount,
    required this.cardAmount,
    required this.left,
  });

  final String id;
  final String name;
  final String currency;

  /// 付款帳戶的幣別。
  final num amount;

  /// 換成這張卡的幣別。
  final num cardAmount;

  /// 還完還欠多少，卡片的幣別；負數是多繳。
  final num left;
}

/// 還款表單：還哪一張、從哪裡扣、哪一天、還多少。金額和記一筆用同一個鍵盤。
class RepayForm extends ChangeNotifier with AmountInput {
  RepayForm();

  RepayTarget? _target;
  RepayMethod _method = RepayMethod.repayment;
  Account? _payer;
  RepayDebts? _debts;
  DateTime? _picked;

  RepayTarget? get target => _target;
  RepayMethod get method => _method;
  Account? get payer => _payer;
  RepayDebts? get debts => _debts;

  /// 伺服器的信用卡還款只收整數，外幣帳戶也一樣。
  @override
  int get decimals => _method == RepayMethod.transfer
      ? currencyDecimals(_payer?.currency ?? 'TWD')
      : 0;

  /// 沒有自己選日期時，過了午夜跟著換成新的今天。
  DateTime get date => _picked ?? LedgerClock.today();
  bool get isToday => date == LedgerClock.today();

  set date(DateTime day) {
    _picked = LedgerDate.dateOnly(day);
    changed();
  }

  /// 換卡片或換幣別時，原本的數字意思不同，清掉重填。
  void choose(RepayTarget target, Account payer, RepayMethod method) {
    final keep = _target?.id == target.id && _payer?.currency == payer.currency;
    _target = target;
    _payer = payer;
    _method = method;
    _debts = null;
    if (!keep) clearAmount();
    changed();
  }

  /// 剛讀到的欠款，和扣款帳戶、卡片最新的樣子。
  void setDebts(RepayDebts debts, List<Account> accounts) {
    _debts = debts;
    Account fresh(Account old) =>
        accounts.where((a) => a.id == old.id).firstOrNull ?? old;
    _payer = fresh(_payer!);
    if (!_target!.together) {
      _target = RepayTarget.card(fresh(_target!.cards.single));
    }
    changed();
  }

  /// 全部還清要多少。只能填整數時進位，才不會剩零頭。
  num get full =>
      decimals == 0 ? (_debts?.total ?? 0).ceil() : _debts?.total ?? 0;

  /// 上一期帳單還差多少。沒有、還不到，或已經等於全部欠款時是 null。
  num? get bill {
    final card = _target == null || _target!.together
        ? null
        : _target!.cards.single;
    final left = card == null ? null : lastBillLeft(card);
    if (left == null || _debts == null || card!.currency != _payer!.currency) {
      return null;
    }
    final fits = decimals > 0 || left == left.round();
    return left > 0 && left < full && fits ? left : null;
  }

  void fill(num value) => setAmount('$value');

  num get total => result.ok ? result.value : 0;

  bool get tooSmall =>
      result.ok && _debts != null && total < _debts!.least && total > 0;

  /// 比欠款多付多少。
  num get extra =>
      _debts == null || total <= full ? 0 : round2(total - _debts!.total);

  /// 分到每張卡的金額。還沒填好時，先寫現在的欠款。
  List<RepayShare> get shares {
    final cards = _debts?.cards ?? const <RepayOwed>[];
    if (cards.length < 2) {
      return [for (final card in cards) _share(card, total)];
    }
    final parts = total >= cards.length
        ? allocateRepayment(total.round(), [
            for (final card in cards)
              AllocationCard(id: card.id, debt: card.debt.round()),
          ])
        : null;
    return [
      for (final (index, card) in cards.indexed)
        _share(card, parts?[index].amount ?? 0),
    ];
  }

  RepayShare _share(RepayOwed card, num amount) {
    final own = card.currency == _payer?.currency || card.debt == 0
        ? amount
        : round2(amount * card.inCard / card.debt);
    return RepayShare(
      id: card.id,
      name: card.name,
      currency: card.currency,
      amount: amount,
      cardAmount: own,
      left: round2(card.inCard - own),
    );
  }

  /// 扣款帳戶還完款剩多少。
  num get payerLeft => round2((_payer?.balance ?? 0) - total);
}
