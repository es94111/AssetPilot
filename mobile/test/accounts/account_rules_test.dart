// 帳戶頁的算法。數字和網頁的 tests/lib/accounts.test.ts 相同，兩邊要算出一樣的結果。
import 'package:assetpilot/credit_card_repayment_allocation.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/accounts/account_rules.dart';
import 'package:assetpilot/screens/accounts/account_sections.dart';
import 'package:assetpilot/screens/accounts/repay_form.dart';
import 'package:assetpilot/screens/accounts/repay_plan.dart';
import 'package:flutter_test/flutter_test.dart';

Account _account(
  String id, {
  String category = 'bank',
  String currency = 'TWD',
  num balance = 0,
  num? twd,
  bool exclude = false,
  bool active = true,
  Map<String, Object?> more = const {},
}) => Account.fromJson({
  'id': id,
  'name': id,
  'category': category,
  'currency': currency,
  'balance': balance,
  'twdAccumulated': twd ?? balance,
  'excludeFromTotal': exclude,
  'isActive': active,
  ...more,
});

Account _card(
  String id,
  num balance, {
  String currency = 'TWD',
  String? bank = 'bank',
  bool active = true,
  Map<String, Object?> more = const {},
}) => _account(
  id,
  category: 'credit_card',
  currency: currency,
  balance: balance,
  active: active,
  more: {'linkedBankId': bank, ...more},
);

RepayOwed _owed(String id, num debt, {String currency = 'TWD', num? inCard}) =>
    RepayOwed(
      id: id,
      name: id,
      currency: currency,
      debt: debt,
      inCard: inCard ?? debt,
    );

void main() {
  test('分組的順序固定，停用的卡片在最後，沒有帳戶的組不出現', () {
    final groups = groupAccounts([
      _card('old', 0, active: false),
      _account('broker', category: 'securities'),
      _card('visa', -10),
      _account('cash', category: 'cash'),
      _account('odd', category: 'legacy'),
    ]);
    expect(groups.keys, AccountGroup.values);
    expect(groupAccounts([_account('a')]).keys, [AccountGroup.cash]);
  });

  test('小計只算計入總資產又有匯率的，信用卡只加欠款', () {
    final groups = groupAccounts([
      _account('a', balance: 1000),
      _account('hidden', balance: 500, exclude: true),
      _account('thb', currency: 'THB', balance: 300),
      _account('usd', currency: 'USD', balance: 10, twd: 314.2),
      _card('owe', -200),
      _card('extra', 50),
    ]);
    // 總資產讀到了（說 THB 沒有匯率），或還沒讀到，結果都一樣。
    for (final missing in [
      ['THB'],
      null,
    ]) {
      expect(groupTotal(groups[AccountGroup.cash]!, missing), 1314.2);
      expect(groupTotal(groups[AccountGroup.card]!, missing), -200);
    }
  });

  test('證券、其他與多繳的錢另外列，和首頁的「現金與銀行」加得起來', () {
    final inside = cashElsewhere([
      _account('a', balance: 1000),
      _account('broker', category: 'securities', balance: 300),
      _card('extra', 50),
      _card('owe', -200),
      _account('odd', category: 'legacy', balance: 7),
    ], const []);
    expect(inside, (securities: 300, other: 7, prepaid: 50));
  });

  test('沒有匯率的外幣看得出來：設過的匯率剛好是 1 不算', () {
    final thb = _account('thb', currency: 'THB', balance: 300);
    expect(thb.lacksRate(null), isTrue);
    expect(thb.lacksRate(['THB']), isTrue);
    expect(thb.lacksRate([]), isFalse);
    expect(_account('t', currency: 'THB').lacksRate(null), isFalse);
    expect(
      _account('u', currency: 'USD', balance: 10, twd: 314.2).lacksRate(null),
      isFalse,
    );
    // 不計入總資產的帳戶，伺服器不會說它沒有匯率，只能看換算後的數字。
    expect(
      _account(
        'x',
        currency: 'BTN',
        balance: 700,
        exclude: true,
      ).lacksRate(const []),
      isTrue,
    );
  });

  test('結帳日還有幾天，跨年也對；上一期帳單還差多少不會是負的', () {
    final today = DateTime(2026, 12, 24);
    Account closing(String? end) => _card('c', 0, more: {'cycleEnd': end});
    expect(daysToClose(closing('2027-01-12'), today), 19);
    expect(closingText(closing('2027-01-12'), today), '1/12 結帳，還有 19 天');
    expect(daysToClose(closing('2026-12-24'), today), 0);
    expect(daysToClose(closing(null), today), isNull);

    num? left(num? spent, num? paid) => lastBillLeft(
      _card(
        'c',
        0,
        more: {'lastCycleSpending': spent, 'lastCyclePayment': paid},
      ),
    );
    expect(left(9215.1, 9000), 215.1);
    expect(left(100, 300), 0);
    expect(left(null, null), isNull);
  });

  test('帳單的範圍，跨到去年的寫出年份', () {
    final today = DateTime(2026, 12, 24);
    expect(dateRange('2026-11-13', '2026-12-12', today), '11/13–12/12');
    expect(dateRange('2026-12-13', '2027-01-12', today), '12/13–1/12');
    expect(dateRange('2025-11-13', '2025-12-12', today), '11/13–2025/12/12');
    expect(dateRange('', '', today), '');
  });

  test('走勢：開始記帳以前的 0 不畫，和上個月底比', () {
    AccountHistory history(List<num> values) => AccountHistory.fromJson({
      'points': [
        for (final (at, value) in values.indexed)
          {
            'date': ['2026-10-31', '2026-11-30', '2026-12-24'][at],
            'balance': value,
          },
      ],
    });
    expect(history([0, 48000, 50000]).points, hasLength(2));
    expect(history([0, 48000, 50000]).change, 2000);
    expect(history([-300, -1200, -900]).change, 300);
    expect(history([0, 0, 5]).worthDrawing, isFalse);
    expect(history([0, 0, 0]).points, isEmpty);
  });

  test('可以還的：同一個帳戶扣兩張以上才有「一起還」，沒有欠款的卡不列', () {
    List<String> ids(List<Account> accounts) => [
      for (final target in RepayPlan(accounts).targets) target.id,
    ];
    expect(
      ids([
        _account('bank'),
        _card('one', -10),
        _card('two', -20),
        _card('paid', 0),
        _card('free', -5, bank: null),
      ]),
      ['bank:bank', 'one', 'two', 'free'],
    );
    expect(ids([_account('bank'), _card('one', -10)]), ['one']);
  });

  test('還款的方法：只挑一張用轉帳，唯一的一張和一起還用信用卡還款，幣別不同又不是唯一時不能還', () {
    final bank = _account('bank');
    final cash = _account('wallet', category: 'cash');
    final usd = _account('usd', currency: 'USD');
    final (one, two) = (_card('one', -10), _card('two', -20));
    final dollar = _card('dollar', -3.5, currency: 'USD');
    RepayMethod? method(Account card, Account payer, List<Account> all) =>
        RepayPlan(all).method(RepayTarget.card(card), payer);
    expect(method(one, bank, [bank, one]), RepayMethod.repayment);
    expect(method(one, bank, [bank, one, two]), RepayMethod.transfer);
    expect(method(one, cash, [bank, cash, one]), RepayMethod.transfer);
    expect(method(one, two, [bank, one, two]), isNull);
    expect(method(dollar, bank, [bank, dollar]), RepayMethod.repayment);
    expect(method(dollar, bank, [bank, dollar, one]), isNull);
    expect(
      RepayPlan([bank, cash, one, two])
          .method(RepayTarget.together(bank, [one, two]), cash),
      isNull,
    );
    // 美元帳戶還美元卡要能付到小數，信用卡還款只收整數。
    final own = _card('dollar', -3.5, currency: 'USD', bank: 'usd');
    expect(method(own, usd, [usd, own]), RepayMethod.transfer);
    final form = RepayForm()
      ..choose(RepayTarget.card(own), usd, RepayMethod.transfer);
    expect(form.decimals, 2);
    form.choose(RepayTarget.card(own), usd, RepayMethod.repayment);
    expect(form.decimals, 0);

    final all = [cash, _account('other'), bank, one, two];
    expect(
      [for (final a in RepayPlan(all).payers(RepayTarget.card(one))) a.id],
      ['bank', 'other', 'wallet'],
    );
  });

  group('還完剩多少', () {
    RepayForm form(
      List<RepayOwed> cards,
      num amount, {
      String currency = 'TWD',
      RepayMethod method = RepayMethod.repayment,
    }) {
      final payer = _account('bank', currency: currency);
      return RepayForm()
        ..choose(
          cards.length > 1
              ? RepayTarget.together(payer, const [])
              : RepayTarget.card(_card(cards.single.id, -1)),
          payer,
          method,
        )
        ..setDebts(RepayDebts(cards), const [])
        ..fill(amount);
    }

    test('多張照欠款比例分，外幣寫出卡片那一邊，多繳是負的', () {
      final two = [_owed('a', 300), _owed('b', 100)];
      expect(
        [for (final s in form(two, 200).shares) (s.amount, s.left)],
        [(150, 150), (50, 50)],
      );
      expect(form(two, 1).tooSmall, isTrue);
      expect(form([_owed('a', 300)], 320).shares.single.left, -20);
      final share = form([
        _owed('d', 314, currency: 'USD', inCard: 10),
      ], 157).shares.single;
      expect((share.cardAmount, share.left), (5, 5));
      expect(
        form(
          [_owed('a', .3, currency: 'USD')],
          .1,
          currency: 'USD',
          method: RepayMethod.transfer,
        ).shares.single.left,
        .2,
      );
    });

    test('和伺服器的分配規則一樣', () {
      final cards = [_owed('a', 12450), _owed('b', 7239), _owed('c', 1)];
      final parts = allocateRepayment(5000, [
        for (final card in cards)
          AllocationCard(id: card.id, debt: card.debt.toInt()),
      ]);
      expect(
        [for (final share in form(cards, 5000).shares) share.amount],
        [for (final part in parts) part.amount],
      );
    });

    test('超過欠款與欠款剛好被別人改過，都看得出來', () {
      final (a, b) = (_owed('a', 300), _owed('b', 100));
      expect(form([a, b], 400).extra, 0);
      expect(form([a, b], 401).extra, 1);
      bool same(List<RepayOwed> now) =>
          RepayDebts([a, b]).sameAs(RepayDebts(now));
      expect(same([b, a]), isTrue);
      expect(same([a]), isFalse);
      expect(same([a, _owed('b', 90)]), isFalse);
    });
  });
}
