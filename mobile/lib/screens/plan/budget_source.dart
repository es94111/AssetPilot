import 'dart:async';

import '../../api_client.dart';
import '../../app_widget_sync.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../home/home_data.dart';
import 'budget_history.dart';
import 'budget_math.dart';
import 'old_server.dart';
import 'plan_models.dart';
import 'plan_source.dart';

String monthKey(DateTime month) => dayText(month).substring(0, 7);

/// 預算頁一個月要用的全部內容。
class BudgetMonth {
  BudgetMonth({
    required this.home,
    required this.budgets,
    required this.previous,
    required this.categories,
    required this.recurring,
  });

  /// 大數字、已花、固定支出先留，都和首頁用同一份資料。
  final HomeData home;
  final List<Budget> budgets;

  /// 前一個月的預算，用來複製。
  final List<Budget> previous;
  final Map<String, Category> categories;
  final List<Recurring> recurring;

  DateTime get month => home.month;

  late final Budget? total = budgets.where((b) => b.isTotal).firstOrNull;

  late final List<BudgetLine> lines = budgetLines(
    budgets: budgets,
    categories: categories,
    recurring: recurring,
    month: month,
    today: home.current ? home.today : null,
  );

  late final List<UnbudgetedSpend> others = unbudgeted(
    spending: [
      for (final c in home.expenseCategories)
        (id: c.id, name: c.name, color: c.color, amount: c.amount),
    ],
    budgets: budgets,
    categories: categories,
  );
}

class BudgetSource extends PlanSource<BudgetMonth> {
  final _months = <String, ({BudgetMonth data, DateTime at})>{};

  final _histories = <String, Future<BudgetHistory>>{};

  /// 前三個月的花費，看到這個月時就先讀，按下「調整預算」不用等。
  /// 讀不到時是空的，下次再試。
  Future<BudgetHistory> history(DateTime month) {
    final key = monthKey(month);
    return _histories[key] ??= BudgetHistory.load(month).catchError((_) {
      _histories.remove(key);
      return BudgetHistory.none;
    });
  }

  /// 正在看的月份，null 是本月。
  DateTime? _month;

  DateTime get _thisMonth {
    final today = LedgerClock.today();
    return DateTime(today.year, today.month);
  }

  DateTime get month => _month ?? data?.month ?? _thisMonth;
  bool get isCurrent => !month.isBefore(_thisMonth);

  @override
  Future<BudgetMonth> fetch([bool retry = true]) async {
    final ledger = api.activeLedgerId;
    final asked = _month;
    final month = asked ?? _thisMonth;
    final previous = DateTime(month.year, month.month - 1);
    final thisMonth = api.budgets(monthKey(month));
    final allRecurring = api.recurring();
    final [home as Map<String, dynamic>, ...lists] = await Future.wait<Object>([
      api
          .home(asked == null ? null : monthKey(asked))
          .catchError(
            (Object _) => homeForBudget(
              monthKey(month),
              budgets: thisMonth,
              recurring: allRecurring,
            ),
            test: (error) => error is ApiException && error.serverOld,
          ),
      thisMonth,
      api.budgets(monthKey(previous)),
      api.categories(),
      allRecurring,
    ]);
    final [budgets, before, categories, recurring] = [
      for (final list in lists) planRows(list as List),
    ];
    if (asked == null && stillOn(ledger)) {
      unawaited(LedgerClock.learn(home, ledgerId: ledger));
    }
    final next = BudgetMonth(
      home: HomeData.fromJson(home),
      budgets: [for (final row in budgets) Budget.fromJson(row)],
      previous: [for (final row in before) Budget.fromJson(row)],
      categories: {
        for (final row in categories) '${row['id']}': Category.fromJson(row),
      },
      recurring: [for (final row in recurring) Recurring.fromJson(row)],
    );
    // 手機的日期和帳本不同天時，大數字和下面的預算要是同一個月。
    if (next.month != month && retry) return fetch(false);
    return next;
  }

  @override
  void loaded(BudgetMonth data) {
    _months[monthKey(data.month)] = (data: data, at: DateTime.now());
    // 帳目可能剛改過，建議的金額也重新算。
    _histories.remove(monthKey(data.month));
    if (!api.activeLedgerReadOnly) unawaited(history(data.month));
    // 桌面小工具只顯示個人帳本，看共用帳本時不能蓋掉。
    if (!data.home.current || !api.isPersonalLedger) return;
    unawaited(
      AppWidgetSync.updateBudgetAlerts(
        yearMonth: monthKey(data.month),
        budgets: data.budgets,
        categoryNames: {
          for (final category in data.categories.values)
            category.id: category.name,
        },
      ),
    );
  }

  /// 沒有自己選月份的人，換月時跟著到新的月份。
  @override
  void onNewDay() {
    if (_month != null && _month!.isBefore(_thisMonth)) return;
    final shown = data?.home;
    if (shown != null && shown.today == LedgerClock.today()) return;
    unawaited(load());
  }

  /// 未來的月份沒有東西可看，停在本月。
  void shiftMonth(int delta) {
    final target = DateTime(month.year, month.month + delta);
    if (target.isAfter(_thisMonth)) return;
    _month = target == _thisMonth ? null : target;
    final known = _months[monthKey(target)];
    reset(known?.data, known?.at);
  }
}
