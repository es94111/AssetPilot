import 'dart:async';

import '../../app_widget_sync.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../transactions/tx_refs.dart';
import 'plan_dates.dart';
import 'plan_models.dart';
import 'plan_source.dart';
import 'plan_words.dart';

/// 固定收支為什麼停住。
enum RecurringTrouble { category, account, card, unknown }

/// 固定收支頁的內容，已經分好組、排好順序。
class RecurringBook {
  RecurringBook({
    required this.items,
    required this.refs,
    required this.suggestions,
    required this.today,
  }) {
    // 同一天的收入在前、支出在後，同類照金額大到小，和網頁相同。
    int byDate(Recurring a, Recurring b) {
      final gap = (a.next ?? today).compareTo(b.next ?? today);
      if (gap != 0) return gap;
      if (a.expense != b.expense) return a.expense ? 1 : -1;
      final size = b.charge.compareTo(a.charge);
      return size != 0 ? size : name(a).compareTo(name(b));
    }

    final week = DateTime(today.year, today.month, today.day + days);
    for (final item in [...items]..sort(byDate)) {
      if (!item.isActive) {
        paused.add(item);
      } else if (item.needsAttention) {
        stuck.add(item);
      } else if (item.next?.isAfter(week) ?? true) {
        later.add(item);
      } else {
        soon.add(item);
      }
    }
    for (final item in items) {
      final runs = item.dueBetween(today, week).length;
      if (item.expense) {
        soonCount += runs;
        soonAmount += item.charge * runs;
      }
      if (!item.isActive || item.needsAttention) continue;
      if (item.expense) {
        monthlyExpense += item.monthly;
      } else {
        monthlyIncome += item.monthly;
      }
    }
  }

  /// 和首頁「即將發生」同樣看今天到 7 天後。
  static const days = 7;

  final List<Recurring> items;
  final TxRefs refs;
  final List<RecurringSuggestion> suggestions;
  final DateTime today;

  final stuck = <Recurring>[], soon = <Recurring>[];
  final later = <Recurring>[], paused = <Recurring>[];

  /// 7 天內會付幾次、共多少，包含不計入統計的。
  int soonCount = 0;
  num soonAmount = 0;

  /// 換算成一個月平均多少。每年繳一次的也攤進來。
  num monthlyExpense = 0, monthlyIncome = 0;

  String name(Recurring item) =>
      recurringName(item, refs.category(item.categoryId));

  RecurringTrouble trouble(Recurring item) {
    final account = refs.account(item.accountId);
    if (refs.category(item.categoryId) == null) {
      return RecurringTrouble.category;
    }
    if (account == null) return RecurringTrouble.account;
    return account.isActive ? RecurringTrouble.unknown : RecurringTrouble.card;
  }
}

class RecurringSource extends PlanSource<RecurringBook> {
  @override
  Future<RecurringBook> fetch() async {
    final [items, categories, accounts, suggestions] = await Future.wait([
      api.recurring(),
      api.categories(),
      api.accounts(),
      // 建議只是多給的，讀不到時照樣看得到自己的固定收支。
      if (api.activeLedgerReadOnly)
        Future.value(const [])
      else
        api
            .recurringSuggestions()
            .then((json) => json['suggestions'] as List? ?? const [])
            .catchError((_) => const []),
    ]);
    return RecurringBook(
      items: [for (final row in planRows(items)) Recurring.fromJson(row)],
      refs: TxRefs(
        accounts: [for (final row in planRows(accounts)) Account.fromJson(row)],
        categories: [
          for (final row in planRows(categories)) Category.fromJson(row),
        ],
      ),
      suggestions: [
        for (final row in planRows(suggestions))
          RecurringSuggestion.fromJson(row),
      ],
      today: LedgerClock.today(),
    );
  }

  @override
  void loaded(RecurringBook data) {
    // 桌面小工具只顯示個人帳本，看共用帳本時不能蓋掉。
    if (!api.isPersonalLedger) return;
    unawaited(
      AppWidgetSync.updateRecurringReminders(
        recurring: data.items,
        categoryNames: {for (final c in data.refs.categories) c.id: c.name},
        accountNames: {for (final a in data.refs.accounts) a.id: a.name},
        accounts: data.refs.accounts,
      ),
    );
  }
}
