// 有金額時，哪些操作會改到幣別。每一條路徑都在 `add_money.dart` 的表裡。
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/add/add_form.dart';
import 'package:assetpilot/screens/add/add_habits.dart';
import 'package:flutter_test/flutter_test.dart';

import 'add_harness.dart';

void main() {
  setUpAdd();

  final accounts = [for (final a in fixtureAccounts()) Account.fromJson(a)];
  final categories = [
    for (final c in fixtureCategories()) Category.fromJson(c),
  ];

  AddForm load(AddForm form, [List<Account>? list]) {
    addTearDown(form.dispose);
    return form..setData(list ?? accounts, categories);
  }

  AddForm yen({String account = '現金回饋卡', String type = 'expense'}) => AddForm(
    copyOf: fixtureTxn({
      'type': type,
      'amount': 5880,
      'originalAmount': 28000,
      'currency': 'JPY',
      'fxRate': '0.21',
      'accountId': account,
    }),
  );

  void same(AddForm form, String amount, String currency) =>
      expect((form.result.text, form.currency), (amount, currency));

  /// 最近用的是日幣帳戶。
  const lastYen = AddHabits(lastAccountId: '日幣帳戶');

  group('程式自動換，幣別不變', () {
    test('讀到帳戶以前就打了金額，預設帳戶挑同幣別的', () {
      final form = AddForm()
        ..setHabits(lastYen)
        ..typeDigits('120');
      load(form);
      same(form, '120', 'TWD');
      expect(form.account!.currency, 'TWD');
    });

    test('Siri 只帶金額，最近用的是日幣帳戶也不變成日圓', () {
      final form = AddForm(prefill: const AddPrefill(amount: '120'))
        ..setHabits(lastYen);
      load(form);
      same(form, '120', 'TWD');
    });

    test('使用習慣晚一點才到', () {
      final form = load(AddForm())..typeDigits('120');
      form.setHabits(lastYen);
      same(form, '120', 'TWD');
    });

    test('自己先選了幣別、還沒打金額，習慣到了也不換', () {
      final form = load(AddForm())..setCurrency('USD');
      form.setHabits(lastYen);
      expect(form.currency, 'USD');
    });

    test('再記一筆時原本的卡停用：換可用的帳戶，留著日圓', () {
      final form = load(yen(account: '舊卡'));
      same(form, '28000', 'JPY');
      expect(form.account!.id, isNot('舊卡'));
      expect(form.account!.currency, 'TWD', reason: '原本是用台幣卡刷的');
      expect(form.takeCurrencyChange(), isNull);
    });

    test('重新讀取後帳戶不見了', () {
      final form = load(AddForm())..typeDigits('120');
      final gone = form.accountId;
      form.setData([
        for (final a in accounts.reversed)
          if (a.id != gone) a,
      ], categories);
      same(form, '120', 'TWD');
      expect(form.accountId, isNot(gone));
    });

    test('支出、收入互換，停用的卡換掉也不變', () {
      final form = load(yen(type: 'income', account: '舊卡'));
      form.setType('expense');
      same(form, '28000', 'JPY');
      expect(form.account!.id, isNot('舊卡'));
    });

    test('支出 → 轉帳 → 支出：回到原本的幣別與帳戶', () {
      final form = load(yen())..setType('transfer');
      same(form, '28000', 'JPY');
      expect(form.accountId, '日幣帳戶', reason: '轉帳的金額就是轉出帳戶的幣別');
      form.setType('expense');
      same(form, '28000', 'JPY');
      expect(form.accountId, '現金回饋卡');
    });

    test('切到轉帳但沒有同幣別的帳戶：請使用者選，不自己換', () {
      final form = load(yen(), [
        for (final a in accounts)
          if (a.currency != 'JPY') a,
      ])..setType('transfer');
      same(form, '28000', 'JPY');
      expect(form.accountId, isNull);
      form.pickToAccount('薪轉戶');
      expect(form.check(), AddProblem.account);
    });

    test('還沒打金額時切換，外幣也要還原', () {
      final form = load(AddForm())
        ..setCurrency('USD')
        ..setType('transfer');
      expect(form.currency, 'TWD');
      form.setType('expense');
      expect(form.currency, 'USD');
    });

    test('在轉帳才打的金額，切回支出不會變成先前選的美元', () {
      final form = load(AddForm())
        ..setCurrency('USD')
        ..setType('transfer')
        ..typeDigits('500')
        ..setType('expense');
      same(form, '500', 'TWD');
    });

    test('分類記住的帳戶是別的幣別', () {
      final form = load(AddForm())
        ..setHabits(AddHabits(uses: {'咖啡': CategoryUse(accountId: '日幣帳戶')}))
        ..typeDigits('120')
        ..pickCategory('咖啡');
      same(form, '120', 'TWD');
    });
  });

  group('使用者自己換，幣別跟著換並說出來', () {
    test('選帳戶，可以改回原本的幣別', () {
      final form = load(AddForm())
        ..typeDigits('120')
        ..pickAccount('日幣帳戶');
      expect(form.currency, 'JPY');
      expect(form.currencySwitches, 1);
      expect(form.takeCurrencyChange(), 'TWD');
      expect(form.takeCurrencyChange(), isNull, reason: '只說一次');
      form.undoCurrencyChange();
      expect((form.currency, form.accountId), ('TWD', '日幣帳戶'));
    });

    test('轉帳選轉出帳戶，改回時連帳戶一起還原', () {
      final form = load(AddForm(prefill: const AddPrefill(type: 'transfer')))
        ..typeDigits('500');
      final before = form.accountId;
      form.pickAccount('日幣帳戶');
      expect(form.takeCurrencyChange(), 'TWD');
      form.undoCurrencyChange();
      expect((form.currency, form.accountId), ('TWD', before));
    });

    test('轉帳對調', () {
      final form = load(AddForm(prefill: const AddPrefill(type: 'transfer')))
        ..typeDigits('500')
        ..pickToAccount('日幣帳戶')
        ..swapAccounts();
      expect(form.currency, 'JPY');
      expect(form.takeCurrencyChange(), 'TWD');
    });

    test('自己選幣別不用再提醒', () {
      final form = load(AddForm())
        ..typeDigits('120')
        ..setCurrency('USD');
      expect(form.currency, 'USD');
      expect(form.takeCurrencyChange(), isNull);
    });

    test('還沒有金額就不用提醒', () {
      final form = load(AddForm())..pickAccount('日幣帳戶');
      expect(form.currency, 'JPY');
      expect(form.takeCurrencyChange(), isNull);
    });
  });

  group('帶進來的內容用原本的幣別', () {
    test('捷徑指定日幣帳戶', () {
      final form = load(
        AddForm(
          prefill: const AddPrefill(amount: '1200', account: '日幣帳戶'),
        ),
      );
      same(form, '1200', 'JPY');
    });

    test('接續上次沒存的', () {
      final saved =
          (load(AddForm())
                ..typeDigits('30')
                ..setCurrency('USD'))
              .toJson();
      final form = load(AddForm())..restore(saved);
      same(form, '30', 'USD');
    });

    test('只有日幣帳戶的人，打開就是日圓；先打了金額會說出來', () {
      final only = [
        for (final a in accounts)
          if (a.currency == 'JPY') a,
      ];
      expect(load(AddForm(), only).currency, 'JPY');
      final early = AddForm()..typeDigits('120');
      load(early, only);
      expect(early.currency, 'JPY');
      expect(early.takeCurrencyChange(), 'TWD');
    });
  });

  group('編輯外幣刷卡的手續費', () {
    AddForm edit(Map<String, dynamic> more) => load(
      AddForm(
        existing: fixtureTxn({
          'amount': 325,
          'originalAmount': 10,
          'currency': 'USD',
          'fxRate': '32.5',
          'fxFee': 12,
          ...more,
        }),
      ),
    );

    test('沒有動過就原樣送出', () {
      final form = edit({})..setNote('改備註');
      expect(form.body(), containsPair('fxFee', 12));
    });

    test('清空就明確要求重新計算；本來就沒有的不送，伺服器會維持原狀', () {
      final cleared = edit({})..fxFee = '';
      expect(cleared.body(), containsPair('fxFee', null));
      final none = edit({'fxFee': 0});
      expect(none.body().keys, isNot(contains('fxFee')));
    });

    test('帳戶現在沒有費率，原本的手續費也留著', () {
      expect(edit({'accountId': '薪轉戶'}).body(), containsPair('fxFee', 12));
    });

    test('換了帳戶就重新算', () {
      final form = edit({'accountId': '薪轉戶'})..pickAccount('行動支付');
      form.setCurrency('USD');
      expect(form.body().keys, isNot(contains('fxFee')));
    });
  });
}
