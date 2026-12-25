import 'package:flutter/foundation.dart';

import '../reports/report_model.dart';

/// 行事曆的計算：每天有什麼、這段期間花了多少、接下來還有多少。算法和網頁的
/// `components/features/calendar/model.ts` 相同，兩邊用同一組例子測試。
///
/// 日期都是 `2026-12-24` 這種字串。

enum CalendarView { month, week }

/// 照這個順序排：已經發生的在前，預計的在後。
enum CalendarKind { transaction, dividend, recurring }

@immutable
class CalendarEvent {
  const CalendarEvent({
    required this.id,
    required this.date,
    required this.kind,
    required this.type,
    this.note = '',
    this.currency = 'TWD',
    this.amount,
    this.category = '',
    this.account = '',
    this.frequency = '',
    this.symbol = '',
    this.stock = '',
    this.cash = 0,
    this.shares = 0,
  });

  static CalendarEvent? fromJson(Map<String, dynamic> json) {
    final kind = CalendarKind.values.asNameMap()[json['kind']];
    if (kind == null) return null;
    String text(String key) => '${json[key] ?? ''}'.trim();
    return CalendarEvent(
      id: text('id'),
      date: text('date'),
      kind: kind,
      type: text('type'),
      note: text('note'),
      currency: text('currency').isEmpty ? 'TWD' : text('currency'),
      amount: json['amount'] as num?,
      category: text('categoryName'),
      account: text('accountName'),
      frequency: text('frequency'),
      symbol: text('stockSymbol'),
      stock: text('stockName'),
      cash: json['cashDividend'] as num? ?? 0,
      shares: json['stockDividendShares'] as num? ?? 0,
    );
  }

  final String id, date;
  final CalendarKind kind;

  /// expense、income、transfer_in、transfer_out、dividend。
  final String type;
  final String note, currency;

  /// 原幣的金額，股利沒有。
  final num? amount;
  final String category, account, frequency;

  /// 股利才有：代號、名稱、現金、配股。
  final String symbol, stock;
  final num cash, shares;

  bool get isTransfer => type.startsWith('transfer');
  bool get inTwd => currency == 'TWD';

  /// 交易的編號，事件的 id 前面多了種類。
  String get transactionId => id.replaceFirst('transaction:', '');
}

typedef DayTotal = ({num income, num expense});

/// 伺服器的回應。
@immutable
class CalendarData {
  const CalendarData({
    required this.from,
    required this.to,
    required this.events,
    required this.totals,
  });

  factory CalendarData.fromJson(Map<String, dynamic> json) {
    final range = json['range'] as Map;
    return CalendarData(
      from: '${range['from']}',
      to: '${range['to']}',
      events: [
        for (final row in json['events'] as List? ?? const [])
          ?CalendarEvent.fromJson((row as Map).cast<String, dynamic>()),
      ],
      totals: {
        for (final MapEntry(:key, :value)
            in (json['dailyTotals'] as Map? ?? const {}).entries)
          '$key': (
            income: (value as Map)['income'] as num? ?? 0,
            expense: value['expense'] as num? ?? 0,
          ),
      },
    );
  }

  final String from, to;
  final List<CalendarEvent> events;

  /// 台幣，只算計入統計的收支。沒有收支的日期不在裡面。
  final Map<String, DayTotal> totals;

  /// 補上另一段。兩段重疊的日子只留一份。
  CalendarData join(CalendarData other) => CalendarData(
    from: from.compareTo(other.from) < 0 ? from : other.from,
    to: to.compareTo(other.to) > 0 ? to : other.to,
    events: [
      ...events,
      for (final event in other.events)
        if (event.date.compareTo(from) < 0 || event.date.compareTo(to) > 0)
          event,
    ],
    totals: {...other.totals, ...totals},
  );
}

@immutable
class CalendarDay {
  const CalendarDay({
    required this.date,
    this.expense = 0,
    this.income = 0,
    this.level = 0,
    this.events = const [],
  });

  final String date;
  final num expense, income;

  /// 0 沒花錢，1～5 依這段期間裡有花錢的日子排名。
  final int level;
  final List<CalendarEvent> events;

  /// 還沒入帳的固定收支。
  Iterable<CalendarEvent> get planned =>
      events.where((event) => event.kind == CalendarKind.recurring);
  Iterable<CalendarEvent> get dividends =>
      events.where((event) => event.kind == CalendarKind.dividend);

  /// 排好的固定支出合計。外幣不能直接相加，不算。
  num get plannedExpense => planned
      .where((event) => event.type == 'expense' && event.inTwd)
      .fold(0, (sum, event) => sum + (event.amount ?? 0));
}

// ── 日期 ────────────────────────────────────────────────────────

String startOfWeek(String date) => addDays(date, 1 - dayOf(date).weekday);

/// 要畫的日期：月是有這個月的那幾週，週是星期一到星期日。
List<String> calendarDates(String anchor, CalendarView view) {
  final month = view == CalendarView.month;
  final from = startOfWeek(month ? startOfMonth(anchor) : anchor);
  final to = addDays(startOfWeek(month ? endOfMonth(anchor) : anchor), 6);
  return [for (var i = 0; i <= daysFrom(from, to); i++) addDays(from, i)];
}

bool calendarInside(String date, String anchor, CalendarView view) =>
    view == CalendarView.week || date.substring(0, 7) == anchor.substring(0, 7);

/// 讀哪一段。同一段裡換日子時不必重讀；看的是今天所在的那一段時就用今天。
String anchorOf(String day, CalendarView view, String today) {
  String start(String date) =>
      view == CalendarView.month ? startOfMonth(date) : startOfWeek(date);
  return start(day) == start(today) ? today : start(day);
}

/// 往前（-1）或往後（1）一段。
String shiftAnchor(String anchor, CalendarView view, int direction) =>
    view == CalendarView.month
    ? startOfMonth(anchor, direction)
    : addDays(anchor, 7 * direction);

/// 換到前後一段時選哪一天：有今天就選今天，否則選第一天。
String firstDay(String anchor, CalendarView view, String today) =>
    anchorOf(anchor, view, today);

// ── 內容 ────────────────────────────────────────────────────────

/// 1～5，依有花錢的日子排名；沒花錢是 0。只有最多的那天一定是 5。
List<int> rankLevels(List<num> values) {
  final sorted = values.where((value) => value > 0).toList()..sort();
  final flat = sorted.isEmpty || sorted.first == sorted.last;
  return [
    for (final value in values)
      if (value <= 0)
        0
      else if (value == sorted.last && !flat)
        5
      else
        ((sorted.indexOf(value) + sorted.lastIndexOf(value) + 1) /
                2 /
                sorted.length *
                5)
            .ceil()
            .clamp(1, 5),
  ];
}

/// 每一天的內容。[inside] 是要算深淺的日子：看月份時不算前後月份補上的那幾天。
List<CalendarDay> buildDays(
  List<String> dates,
  CalendarData? data,
  bool Function(String date) inside,
) {
  final events = <String, List<CalendarEvent>>{};
  for (final kind in CalendarKind.values) {
    for (final event in data?.events ?? const <CalendarEvent>[]) {
      if (event.kind == kind) (events[event.date] ??= []).add(event);
    }
  }
  final totals = data?.totals ?? const {};
  final levels = rankLevels([
    for (final date in dates) inside(date) ? totals[date]?.expense ?? 0 : 0,
  ]);
  return [
    for (final (i, date) in dates.indexed)
      CalendarDay(
        date: date,
        expense: totals[date]?.expense ?? 0,
        income: totals[date]?.income ?? 0,
        level: levels[i],
        events: events[date] ?? const [],
      ),
  ];
}

/// 今天以後排好的。外幣的固定收支不能直接相加，[foreign] 另外寫筆數。
typedef CalendarAhead = ({int count, num amount, int foreign});

typedef CalendarTotals = ({
  num expense,
  num income,
  CalendarAhead ahead,
  CalendarAhead aheadIncome,

  /// 到期了還沒入帳的固定收支。
  int due,
});

/// 到今天為止的收支，和今天以後排好的。固定收支只是預計，不混進已經花掉的金額。
CalendarTotals summarize(Iterable<CalendarDay> days, String today) {
  num expense = 0, income = 0;
  var due = 0;
  for (final day in days.where((day) => day.date.compareTo(today) <= 0)) {
    expense += day.expense;
    income += day.income;
    due += day.planned.length;
  }
  CalendarAhead ahead(String type, num Function(CalendarDay day) total) {
    var count = 0, foreign = 0;
    num amount = 0;
    for (final day in days.where((day) => day.date.compareTo(today) > 0)) {
      // 先記好的交易，用伺服器的每日合計（計入統計的台幣）。
      if (total(day) > 0) {
        final known = day.events.where(
          (e) => e.kind == CalendarKind.transaction && e.type == type,
        );
        count += known.isEmpty ? 1 : known.length;
        amount += total(day);
      }
      for (final event in day.planned.where((event) => event.type == type)) {
        count++;
        if (event.inTwd) {
          amount += event.amount ?? 0;
        } else {
          foreign++;
        }
      }
    }
    return (count: count, amount: amount, foreign: foreign);
  }

  return (
    expense: expense,
    income: income,
    ahead: ahead('expense', (day) => day.expense),
    aheadIncome: ahead('income', (day) => day.income),
    due: due,
  );
}
