import '../../ledger_clock.dart';
import '../../models.dart';

/// 固定收支與貸款的日期。都是沒有時區的日期，今天由 [LedgerClock] 決定。

DateTime? parseDay(String? text) {
  if (text == null || text.length < 10) return null;
  final date = DateTime.tryParse(text.substring(0, 10));
  return date == null ? null : LedgerDate.dateOnly(date);
}

/// 兩個日期差幾天。用 UTC 算，日光節約時間那天才不會少一天。
int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

int daysInMonth(DateTime month) => DateTime(month.year, month.month + 1, 0).day;

/// 日期加幾個月，超過月底就停在最後一天：1/31 加一個月是 2/28。
DateTime addMonths(DateTime date, int months) =>
    _clamped(date.year, date.month + months, date.day);

DateTime _clamped(int year, int month, int day) {
  final last = DateTime(year, month + 1, 0);
  return DateTime(last.year, last.month, day < last.day ? day : last.day);
}

const frequencies = ['daily', 'weekly', 'monthly', 'yearly'];

/// [prev] 那一期的下一期，規則和伺服器的 `recurring.NextDate` 相同：日子以
/// [start] 為準，1/31 開始的過了 2/28 之後是 3/31，而且不會早於 [start]。
DateTime nextRun(DateTime prev, String frequency, DateTime start) {
  final next = switch (frequency) {
    'daily' => DateTime(prev.year, prev.month, prev.day + 1),
    'weekly' => DateTime(
      prev.year,
      prev.month,
      prev.day + 7 - prev.weekday + start.weekday,
    ),
    'yearly' => _clamped(prev.year + 1, start.month, start.day),
    _ => _clamped(prev.year, prev.month + 1, start.day),
  };
  return next.isBefore(start) ? start : next;
}

/// 新增或編輯時看的「接下來幾次」。[last] 是已經入帳的最後一期。
///
/// 還沒入帳過時，伺服器會從 [start] 開始補，所以第一次就是 [start]。
List<DateTime> nextRuns(
  DateTime start,
  String frequency, {
  DateTime? last,
  int count = 3,
}) {
  final runs = <DateTime>[];
  var next = last == null ? start : nextRun(last, frequency, start);
  while (runs.length < count) {
    runs.add(next);
    next = nextRun(next, frequency, start);
  }
  return runs;
}

extension RecurringDates on Recurring {
  DateTime? get start => parseDay(startDate);

  /// 下一次入帳。暫停的也有，但不會真的入帳。
  DateTime? get next => parseDay(nextDate) ?? start;

  bool get expense => type != 'income';

  /// 帳上會多出來的金額。國外刷卡手續費另外記一筆，所以要加上去，
  /// 才和首頁「即將發生」的合計相同。
  num get charge => amount.round() + (expense && fxFee > 0 ? fxFee.round() : 0);

  /// 會實際入帳的日期，[from] 到 [through] 都包含。停住的不會入帳。
  List<DateTime> dueBetween(DateTime from, DateTime through) {
    final start = this.start;
    var date = next;
    if (!isActive || needsAttention || start == null || date == null) {
      return const [];
    }
    final dates = <DateTime>[];
    // 每天一次、放了很多年沒打開時也不會跑太久。
    for (var i = 0; i < 10000 && !date!.isAfter(through); i++) {
      if (!date.isBefore(from)) dates.add(date);
      date = nextRun(date, frequency, start);
    }
    return dates;
  }

  /// 日期過了還沒入帳，也沒有停住。今天的還會自動記，不算。
  /// 很舊的伺服器不說下一次是哪天，就看不出來。
  bool missed(DateTime today) =>
      isActive &&
      !needsAttention &&
      (parseDay(nextDate)?.isBefore(today) ?? false);

  /// [month] 裡已經入帳幾次。
  int postedIn(DateTime month) {
    final start = this.start, last = parseDay(lastGenerated);
    if (start == null || last == null) return 0;
    final first = DateTime(month.year, month.month);
    final end = DateTime(month.year, month.month + 1, 0);
    // 從前一期算起，跨月的那一週才不會漏掉。
    var date = nextRun(
      switch (frequency) {
        'daily' => DateTime(first.year, first.month, 0),
        'weekly' => DateTime(first.year, first.month, first.day - 7),
        'yearly' => DateTime(first.year - 1, first.month, first.day),
        _ => DateTime(first.year, first.month, 0),
      },
      frequency,
      start,
    );
    var count = 0;
    while (!date.isAfter(end) && !date.isAfter(last)) {
      if (!date.isBefore(first)) count++;
      date = nextRun(date, frequency, start);
    }
    return count;
  }

  /// 換算成一個月多少。
  num get monthly => switch (frequency) {
    'daily' => charge * 365 / 12,
    'weekly' => charge * 365 / 7 / 12,
    'yearly' => charge / 12,
    _ => charge,
  };
}
