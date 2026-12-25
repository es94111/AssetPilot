import '../../models.dart';
import '../add/amount_expression.dart' show currencyDecimals;
import 'account_rules.dart';

/// 還哪些卡：一張，或同一個帳戶扣款的每一張。
///
/// 伺服器的「信用卡還款」一定把金額分給這個帳戶扣款的每一張卡，不能只挑幾張。
class RepayTarget {
  RepayTarget.card(Account card) : bank = null, cards = [card];
  const RepayTarget.together(Account this.bank, this.cards);

  /// 一起還的時候，從這個帳戶扣。
  final Account? bank;
  final List<Account> cards;

  bool get together => bank != null;
  String get id => together ? 'bank:${bank!.id}' : cards.single.id;
}

/// 記到帳上的兩種方式。
enum RepayMethod {
  /// 伺服器的信用卡還款：鎖住帳本後重算欠款，金額是付款帳戶幣別的整數。
  repayment,

  /// 同幣別的轉帳：可以有小數，重送也不會變成兩筆。
  transfer,
}

/// 能還哪些卡、各能從哪些帳戶扣。規則和網頁的 repayPlan.ts 相同。
class RepayPlan {
  RepayPlan(this.accounts) {
    final cards = accounts.where(_owing).toList();
    final groups = [
      for (final bank in accounts.where((a) => a.isBank))
        if (_from(bank) case final own when own.length > 1)
          RepayTarget.together(bank, own),
    ];
    targets = [
      ...groups,
      for (final card in cards.map(RepayTarget.card))
        // 幣別不同、只能和其他卡一起還的，已經在上面那一組裡。
        if (payers(card).isNotEmpty ||
            !groups.any((g) => g.cards.contains(card.cards.single)))
          card,
    ];
  }

  final List<Account> accounts;
  late final List<RepayTarget> targets;

  static bool _owing(Account account) => account.isCard && account.balance < 0;

  List<Account> _from(Account bank) => [
    for (final card in accounts)
      if (_owing(card) && card.linkedBankId == bank.id) card,
  ];

  /// [payer] 能不能還 [target]、用哪一種方式。不能的時候是 null。
  RepayMethod? method(RepayTarget target, Account payer) {
    if (payer.isCard) return null;
    if (target.together) {
      return payer.id == target.bank!.id ? RepayMethod.repayment : null;
    }
    final card = target.cards.single;
    final alone =
        payer.isBank &&
        card.linkedBankId == payer.id &&
        _from(payer).length == 1;
    if (payer.currency == card.currency) {
      // 外幣有小數，信用卡還款只收整數會還不完，所以改用轉帳。
      return alone && currencyDecimals(payer.currency) == 0
          ? RepayMethod.repayment
          : RepayMethod.transfer;
    }
    return alone ? RepayMethod.repayment : null;
  }

  /// 可以拿來還的帳戶。平常扣款的排第一，再來是其他銀行，最後是現金之類的。
  List<Account> payers(RepayTarget target) {
    final usual = target.bank?.id ?? target.cards.single.linkedBankId;
    final able = [
      for (final account in accounts)
        if (method(target, account) != null) account,
    ];
    return [
      ...able.where((a) => a.id == usual),
      ...able.where((a) => a.id != usual && a.isBank),
      ...able.where((a) => a.id != usual && !a.isBank),
    ];
  }

  /// 從 [start] 打開時先選哪一個：那張卡，或從那個帳戶扣款的卡。
  RepayTarget? first(Account? start) {
    if (start == null) return targets.firstOrNull;
    final own = start.isCard
        ? targets.where((t) => t.id == start.id).firstOrNull ??
              targets
                  .where((t) => t.cards.any((c) => c.id == start.id))
                  .firstOrNull
        : targets
              .where(
                (t) =>
                    t.bank?.id == start.id ||
                    !t.together && t.cards.single.linkedBankId == start.id,
              )
              .firstOrNull;
    return own ?? targets.firstOrNull;
  }
}

/// 一張卡現在欠多少。
class RepayOwed {
  const RepayOwed({
    required this.id,
    required this.name,
    required this.currency,
    required this.debt,
    required this.inCard,
  });

  final String id;
  final String name;
  final String currency;

  /// 用付款帳戶的幣別算。
  final num debt;

  /// 用卡片的幣別算。
  final num inCard;

  bool sameAs(RepayOwed other) =>
      id == other.id && debt == other.debt && inCard == other.inCard;
}

/// 這次要還的卡，現在各欠多少。
class RepayDebts {
  const RepayDebts(this.cards);

  /// `GET /api/accounts/{付款帳戶}/repayment-cards`。
  RepayDebts.fromJson(Map<String, dynamic> json)
    : cards = [
        for (final row in (json['cards'] as List).whereType<Map>())
          _payable(PayableCard.fromJson(row.cast<String, dynamic>())),
      ];

  /// 轉帳直接看卡片的餘額。已經還清時沒有卡。
  RepayDebts.ofCard(Account? card)
    : cards = [
        if (card != null && card.balance < 0)
          RepayOwed(
            id: card.id,
            name: card.name,
            currency: card.currency,
            debt: card.owed,
            inCard: card.owed,
          ),
      ];

  static RepayOwed _payable(PayableCard card) => RepayOwed(
    id: card.id,
    name: card.name,
    currency: card.currency,
    debt: card.debt,
    inCard: card.debtInCardCurrency,
  );

  final List<RepayOwed> cards;

  num get total => round2(cards.fold<num>(0, (sum, card) => sum + card.debt));

  /// 分給好幾張時，每張卡至少要分到 1 塊。
  int get least => cards.length;

  bool sameAs(RepayDebts other) =>
      cards.length == other.cards.length &&
      cards.every((card) => other.cards.any(card.sameAs));
}
