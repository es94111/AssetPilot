// 規劃區的計算：預算不重複加、日期、固定收支的合計、貸款與目標。
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/plan/budget_math.dart';
import 'package:assetpilot/screens/plan/budget_rows.dart';
import 'package:assetpilot/screens/plan/budget_save.dart';
import 'package:assetpilot/screens/plan/plan_dates.dart';
import 'package:assetpilot/screens/plan/plan_words.dart';
import 'package:assetpilot/screens/plan/recurring_rows.dart';
import 'package:assetpilot/screens/plan/recurring_save.dart';
import 'package:assetpilot/screens/plan/recurring_source.dart';
import 'package:assetpilot/screens/transactions/tx_refs.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixture.dart';

final _categories = {
  for (final row in planCategories) '${row['id']}': Category.fromJson(row),
};
final _today = DateTime(2026, 12, 24);

Budget _budget(String? category, num amount, num used) =>
    Budget.fromJson(budget('b-$category', category, amount, used));

Recurring _rule(
  num amount,
  String category,
  String start, {
  String type = 'expense',
  String frequency = 'monthly',
  String last = '',
  String next = '',
  Json more = const {},
}) => Recurring.fromJson(
  rule(
    'r-$category-$start',
    '',
    amount,
    category,
    'bank',
    start,
    type: type,
    frequency: frequency,
    last: last,
    next: next,
    more: more,
  ),
);

/// 一個分類在 12 月的狀況。
BudgetLine _line(
  num amount,
  num used, {
  String category = 'shop',
  int? day = 24,
  List<Recurring> rules = const [],
}) => budgetLines(
  budgets: [_budget(category, amount, used)],
  categories: _categories,
  recurring: rules,
  month: DateTime(2026, 12),
  today: day == null ? null : DateTime(2026, 12, day),
).single;

RecurringBook _book(List<Recurring> items) => RecurringBook(
  items: items,
  refs: TxRefs(
    accounts: [for (final row in planAccounts) Account.fromJson(row)],
    categories: [..._categories.values],
  ),
  suggestions: const [],
  today: _today,
);

void main() {
  group('預算的合計，同一筆支出只算一次', () {
    test('有總預算時只看總預算', () {
      final sum = budgetTotals([
        _budget(null, 45000, 35237),
        _budget('food', 9000, 9194),
        _budget('out', 3000, 2700),
      ], _categories);
      expect(sum, (amount: 45000, used: 35237));
    });

    test('沒有總預算時加起來，父分類已經包含子分類', () {
      final sum = budgetTotals([
        _budget('food', 9000, 9194),
        _budget('out', 3000, 2700),
        _budget('shop', 4000, 921),
      ], _categories);
      expect(sum, (amount: 13000, used: 10115));
    });

    test('只有子分類有設時，各個子分類都算', () {
      final sum = budgetTotals([
        _budget('gym', 1500, 1200),
        _budget('stream', 400, 390),
      ], _categories);
      expect(sum, (amount: 1900, used: 1590));
    });

    test('分類已經刪掉的預算仍然算進去', () {
      final sum = budgetTotals([_budget('deleted', 500, 100)], _categories);
      expect(sum, (amount: 500, used: 100));
    });

    test('沒有設預算的分類要扣掉已經設了預算的子分類', () {
      final rows = unbudgeted(
        spending: [
          (id: 'food', name: '餐飲', color: '', amount: 9000),
          (id: 'shop', name: '購物', color: '', amount: 900),
          (id: '', name: '', color: '', amount: 50),
          (id: 'fun', name: '娛樂', color: '', amount: 1200),
        ],
        budgets: [
          _budget('out', 3000, 2700),
          _budget('shop', 4000, 900),
          _budget('gym', 1500, 1200),
        ],
        categories: _categories,
      );
      expect(rows.map((r) => (r.id, r.amount, r.partial)), [
        ('food', 6300, true),
        ('', 50, false),
      ]);
    });
  });

  group('預算花得怎麼樣', () {
    test('超出最優先，而且不會寫成 100%', () {
      final line = _line(9000, 9010);
      expect(line.pace, BudgetPace.over);
      expect(line.percent, 101);
      expect(_line(9000, 8999).percent, 99);
    });

    test('比平均進度快 10 個百分點以上、照這樣會超出才提醒', () {
      expect(_line(3000, 2700).pace, BudgetPace.fast);
      expect(_line(3000, 2400).pace, BudgetPace.steady);
      expect(_line(3000, 2700).excess, 488);
    });

    test('月初四天還看不出來，過去的月份不比進度', () {
      expect(_line(3000, 1500, day: 4).pace, BudgetPace.steady);
      expect(_line(3000, 1500, day: 5).pace, BudgetPace.fast);
      expect(_line(3000, 2990, day: null).pace, BudgetPace.steady);
      expect(_line(3000, 3000, day: null).pace, BudgetPace.done);
    });

    test('最後一天不說花得快', () {
      expect(_line(3000, 2990, day: 31).pace, BudgetPace.steady);
    });

    test('扣掉還沒付的固定支出就不夠時先提醒', () {
      final gym = _rule(
        1200,
        'gym',
        '2026-03-28',
        last: '2026-11-28',
        next: '2026-12-28',
      );
      final line = _line(2500, 1456, category: 'fun', rules: [gym]);
      expect(line.pace, BudgetPace.short);
      expect(line.lacking, 156);
      expect(line.due, 1);
    });

    test('主要是固定支出的分類不比進度', () {
      final rent = _rule(
        18000,
        'rent',
        '2026-01-05',
        last: '2026-12-05',
        next: '2027-01-05',
      );
      final line = _line(20000, 19449, category: 'live', day: 6, rules: [rent]);
      expect(line.pace, BudgetPace.fixed);
      expect((line.paid, line.due), (1, 0));
      // 名稱就看得出來的，沒有設固定收支也不比。
      expect(
        _line(20000, 18000, category: 'rent', day: 6).pace,
        BudgetPace.fixed,
      );
    });

    test('不計入統計、停住、暫停的固定支出不先留', () {
      Recurring gym(Json more) => _rule(
        1200,
        'gym',
        '2026-03-28',
        last: '2026-11-28',
        next: '2026-12-28',
        more: more,
      );
      for (final more in [
        {'excludeFromStats': true},
        {'needsAttention': true},
        {'isActive': false},
      ]) {
        final line = _line(2500, 1456, category: 'fun', rules: [gym(more)]);
        expect(line.dueAmount, 0, reason: '$more');
      }
    });

    test('要看的排前面，固定支出排最後，子分類跟著父分類', () {
      final lines = budgetLines(
        budgets: [for (final row in planBudgets()) Budget.fromJson(row)],
        categories: _categories,
        recurring: [for (final row in planRules()) Recurring.fromJson(row)],
        month: DateTime(2026, 12),
        today: _today,
      );
      expect(lines.map((l) => l.budget.categoryId), [
        'food',
        'out',
        'fun',
        'shop',
        'move',
        'live',
      ]);
      expect(lines[1].nested, isTrue);
    });
  });

  // 和網頁的 `tests/lib/budgetPlan.test.ts` 同一組數字，兩邊要一起改。
  group('進度的判斷和網頁相同', () {
    BudgetLine pace({
      num amount = 12000,
      num used = 6000,
      int? day = 15,
      num paid = 0,
      num due = 0,
      String category = 'food',
    }) => BudgetLine(
      budget: _budget(category, amount, used),
      category: _categories[category],
      parent: null,
      day: day,
      days: 30,
      paidAmount: paid,
      dueAmount: due,
    );

    test('照這個速度會不會超出', () {
      expect(pace().pace, BudgetPace.steady);
      expect(pace(used: 7100).pace, BudgetPace.steady);
      final fast = pace(used: 9000);
      expect((fast.pace, fast.excess), (BudgetPace.fast, 6000));
      expect(pace(used: 9000, day: 3).pace, BudgetPace.steady);
      expect(pace(used: 11900, day: 30).pace, BudgetPace.steady);
      // 已經付掉的固定支出不會再付一次。
      expect(pace(used: 8000, paid: 5000).pace, BudgetPace.steady);
    });

    test('超出、剛好花完、固定支出還沒付', () {
      final over = pace(used: 12001);
      expect((over.pace, over.percent), (BudgetPace.over, 101));
      final done = pace(used: 12000);
      expect((done.pace, done.percent), (BudgetPace.done, 100));
      expect(pace(used: 11999).percent, 99);
      final short = pace(used: 11000, due: 1500);
      expect((short.pace, short.lacking), (BudgetPace.short, 500));
      expect(pace(used: 24000).percent, 200);
    });

    test('固定支出的分類與過去的月份不推估', () {
      expect(
        pace(amount: 20000, used: 16800, paid: 16800, day: 5).pace,
        BudgetPace.fixed,
      );
      expect(
        pace(used: 11000, day: 6, category: 'rent').pace,
        BudgetPace.fixed,
      );
      expect(pace(used: 11000, day: null).pace, BudgetPace.steady);
      expect(pace(used: 11000, day: null).today, isNull);
    });

    test('寫出來的話', () {
      expect(budgetPace(pace(used: 9000)), '照這個速度會超出 6,000');
      expect(budgetPace(pace()), '照這個速度夠用');
      expect(budgetPace(pace(day: 3)), '用了 50%');
      expect(budgetPace(pace(used: 0)), '用了 0%');
      expect(budgetPace(pace(day: null)), '用了 50%');
      expect(budgetPace(pace(used: 11000, due: 1500)), '扣完固定支出會超出 500');
    });
  });

  group('建議的預算', () {
    test('取整到百元，沒有紀錄時不猜', () {
      expect(suggestBudget(BudgetBasis.lastMonth, [8884, 1, 1]), 8900);
      expect(suggestBudget(BudgetBasis.average, [100, 200, 600]), 300);
      expect(suggestBudget(BudgetBasis.usual, [90000, 8900, 9100]), 9100);
      expect(suggestBudget(BudgetBasis.lastMonth, [42]), 40);
      expect(suggestBudget(BudgetBasis.lastMonth, [2]), 10);
      expect(suggestBudget(BudgetBasis.lastMonth, [130]), 100);
      expect(suggestBudget(BudgetBasis.usual, [5200, 6900]), 6100);
      expect(suggestBudget(BudgetBasis.usual, [0, 0, 0]), isNull);
      expect(suggestBudget(BudgetBasis.average, []), isNull);
      expect(suggestBudget(BudgetBasis.blank, [100]), isNull);
    });

    test('複製上個月時，不動這個月已經有的，略過刪掉的分類', () {
      final changes = copyChanges(
        from: [
          _budget(null, 45000, 0),
          _budget('food', 9000, 0),
          _budget('deleted', 500, 0),
        ],
        current: [_budget('food', 8000, 0)],
        categories: _categories,
      );
      expect(changes.map((c) => (c.categoryId, c.amount)), [('', 45000)]);
    });
  });

  group('固定收支的日期', () {
    test('月底開始的每月都停在月底，過了二月會回到 31 日', () {
      expect(nextRuns(DateTime(2027, 1, 31), 'monthly', count: 4), [
        DateTime(2027, 1, 31),
        DateTime(2027, 2, 28),
        DateTime(2027, 3, 31),
        DateTime(2027, 4, 30),
      ]);
    });

    test('2/29 每年一次，平年記在 2/28，閏年回到 2/29', () {
      expect(nextRuns(DateTime(2028, 2, 29), 'yearly', count: 5), [
        DateTime(2028, 2, 29),
        DateTime(2029, 2, 28),
        DateTime(2030, 2, 28),
        DateTime(2031, 2, 28),
        DateTime(2032, 2, 29),
      ]);
    });

    test('已經入帳過時從下一期算，每週維持同一個星期幾', () {
      expect(
        nextRuns(DateTime(2026, 12, 3), 'weekly', last: DateTime(2026, 12, 24)),
        [DateTime(2026, 12, 31), DateTime(2027, 1, 7), DateTime(2027, 1, 14)],
      );
    });

    test('這個月已經入帳幾次', () {
      final weekly = _rule(
        100,
        'out',
        '2026-10-01',
        frequency: 'weekly',
        last: '2026-12-24',
      );
      expect(weekly.postedIn(DateTime(2026, 12)), 4);
      expect(weekly.postedIn(DateTime(2026, 11)), 4);
      final rent = _rule(1, 'rent', '2026-01-31', last: '2026-11-30');
      expect(rent.postedIn(DateTime(2026, 11)), 1);
      expect(rent.postedIn(DateTime(2026, 12)), 0);
    });

    test('今天、明天、幾天後；快到的跨年日期不寫年份', () {
      expect(planAway(_today, _today), '今天');
      expect(planAway(DateTime(2026, 12, 25), _today), '明天');
      expect(planAway(DateTime(2026, 12, 27), _today), '3 天後');
      expect(planAway(DateTime(2026, 12, 21), _today), '3 天前');
      expect(planSoon(DateTime(2027, 1, 5), _today), '1 月 5 日');
      expect(planSoon(DateTime(2027, 12, 5), _today), '2027 年 12 月 5 日');
      expect(planSoon(DateTime(2025, 12, 5), _today), '2025 年 12 月 5 日');
    });
  });

  group('固定收支的分組與合計', () {
    test('需要處理的、7 天內、之後、暫停的分開，依日期排', () {
      final book = _book([
        for (final row in planRules()) Recurring.fromJson(row),
      ]);
      List<String> ids(List<Recurring> items) => [
        for (final item in items) item.id,
      ];
      expect(ids(book.trouble), ['r7']);
      expect(ids(book.soon), ['r2']);
      expect(ids(book.later), ['r3', 'r6', 'r1', 'r4', 'r5']);
      expect(ids(book.paused), ['r8']);
      expect((book.soonCount, book.soonAmount), (1, 1200));
      expect(book.monthlyIncome, 68500);
    });

    test('日期過了還沒記的排進沒有自動記帳，不算在 7 天內；今天的不算', () {
      final book = _book([
        _rule(100, 'out', '2026-10-20', last: '2026-10-20', next: '2026-11-20'),
        _rule(200, 'shop', '2026-12-23'),
        _rule(400, 'gym', '2026-12-24'),
        _rule(800, 'gym', '2026-12-01', more: {'isActive': false}),
        _rule(1600, 'gym', '2026-12-01', more: {'needsAttention': true}),
      ]);
      expect([for (final item in book.trouble) item.amount], [100, 1600, 200]);
      expect((book.soonCount, book.soonAmount), (1, 400));
      expect(book.canCatchUp, isTrue);
      expect(troubleText(book, book.trouble.first), '從 11 月 20 日起有 2 期還沒記。');
      expect(troubleText(book, book.trouble.last), '12 月 23 日這一期還沒記。');
      // 只有停住的，按了也補不了。
      expect(_book([book.trouble[1]]).canCatchUp, isFalse);
    });

    test('今天和第 7 天都算 7 天內，手續費也算進去', () {
      final book = _book([
        _rule(100, 'out', '2026-12-24'),
        _rule(200, 'shop', '2026-12-31', more: {'fxFee': 5.4}),
        _rule(400, 'gym', '2027-01-01'),
      ]);
      expect((book.soonCount, book.soonAmount), (2, 305));
      expect(book.later.single.amount, 400);
    });

    test('同一天的收入在前、支出在後，同類照金額大到小', () {
      final book = _book([
        _rule(100, 'out', '2026-12-26'),
        _rule(900, 'gym', '2026-12-26'),
        _rule(50, 'salary', '2026-12-26', more: {'type': 'income'}),
        _rule(5, 'out', '2026-12-25'),
      ]);
      expect([for (final item in book.soon) item.amount], [5, 50, 900, 100]);
    });

    test('每週、每年、每天都換成一個月', () {
      num monthly(String frequency) =>
          _rule(1200, 'out', '2026-01-01', frequency: frequency).monthly;
      expect(monthly('monthly'), 1200);
      expect(monthly('yearly'), 100);
      expect(monthly('weekly').round(), 5214);
      expect(monthly('daily'), 36500);
    });

    test('每月平均不含不計入統計的，7 天內要付的照樣算', () {
      const out = {'excludeFromStats': true};
      final book = _book([
        _rule(300, 'shop', '2026-12-26', more: out),
        _rule(700, 'pay', '2027-01-05', type: 'income', more: out),
      ]);
      expect((book.monthlyExpense, book.monthlyIncome), (0, 0));
      expect((book.excluded, book.soonAmount), (2, 300));
    });

    test('說得出為什麼停住', () {
      Recurring at(String category, String account) =>
          Recurring.fromJson(rule('x', '', 1, category, account, '2026-01-01'));
      final book = _book(const []);
      expect(book.why(at('gone', 'bank')), RecurringTrouble.category);
      expect(book.why(at('out', 'gone')), RecurringTrouble.account);
      expect(book.why(at('out', 'old')), RecurringTrouble.card);
    });

    test('外幣換回原幣，存好後認得出是同一筆', () {
      final item = Recurring.fromJson(
        rule(
          'x',
          'Plus',
          640,
          'course',
          'card',
          '2026-02-09',
          more: {'currency': 'USD', 'fxRate': '32'},
        ),
      );
      expect(originalAmount(item), 20);
      // 新的伺服器會給原幣金額，310 ÷ 31 會變成 10。
      final cents = Recurring.fromJson({
        'amount': 310,
        'originalAmount': 9.99,
        'currency': 'USD',
        'fxRate': '31',
      });
      expect(originalAmount(cents), 9.99);
      final body = {
        'type': 'expense',
        'currency': 'USD',
        'amount': 20.01,
        'categoryId': 'course',
        'accountId': 'card',
        'frequency': 'monthly',
        'startDate': '2026-02-09',
        'note': 'Plus',
        'excludeFromStats': false,
      };
      expect(sameRecurring(item, body), isTrue);
      expect(sameRecurring(item, {...body, 'amount': 21}), isFalse);
      expect(sameRecurring(item, {...body, 'currency': 'TWD'}), isFalse);
    });
  });

  test('今天跟著帳本的時區', () {
    LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 24, 12);
    addTearDown(() {
      LedgerClock.overrideUtcNow = null;
      LedgerClock.reset();
    });
    expect(daysBetween(_today, DateTime(2027, 1, 5)), 12);
    expect(daysInMonth(DateTime(2028, 2)), 29);
    expect(addMonths(DateTime(2027, 1, 31), 1), DateTime(2027, 2, 28));
  });
}
