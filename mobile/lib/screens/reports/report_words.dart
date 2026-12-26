import '../../l10n.dart';
import '../../ui/money_format.dart';
import '../plan/plan_widgets.dart' show planMoney;
import 'report_data.dart';
import 'report_model.dart';
import 'report_source.dart' show ReportView;

/// 報表共用的句子。金額用 [planMoney]，隱藏金額時一起遮住。

/// 放在「比」「和」後面時，數字開頭的前面空一格：「和 9 月比」。
String afterWord(String name) =>
    name.startsWith(RegExp('[0-9]')) ? ' $name' : name;

/// `12/24`，不是今年才寫年份。
String shortDay(String date, String today) {
  final day = dayOf(date);
  return date.substring(0, 4) == today.substring(0, 4)
      ? '${day.month}/${day.day}'
      : '${day.year}/${day.month}/${day.day}';
}

String rangeText(ReportRange range, String today) => range.from == range.to
    ? shortDay(range.from, today)
    : '${shortDay(range.from, today)}–${shortDay(range.to, today)}';

/// `12/24 週四`。
String fullDay(String date, String today) =>
    '${shortDay(date, today)} '
    '${trKey('uiAppWeekdays').split(',')[dayOf(date).weekday - 1]}';

/// `12 月`，不是今年才寫年份。[month] 是 `2026-12`。
String monthName(String month, String today) => trKey(
  month.substring(0, 4) == today.substring(0, 4)
      ? 'uiReportsWhenMonth'
      : 'uiReportsWhenMonthOfYear',
  {
    'year': int.parse(month.substring(0, 4)),
    'month': int.parse(month.substring(5, 7)),
  },
);

String periodName(ReportPeriod period) => switch (period) {
  ReportPeriod.thisMonth => trKey('uiReportsPeriodThisMonth'),
  ReportPeriod.lastMonth => trKey('uiReportsPeriodLastMonth'),
  ReportPeriod.last3 => trKey('uiReportsPeriodLast3'),
  ReportPeriod.last6 => trKey('uiReportsPeriodLast6'),
  ReportPeriod.thisYear => trKey('uiReportsPeriodThisYear'),
  ReportPeriod.custom => trKey('uiReportsPeriodCustom'),
};

/// 「12 月」「近 3 個月」「12/2–12/20」。
String whenText(ReportPeriod period, ReportRange range, String today) {
  final day = dayOf(range.from);
  final date = {'year': day.year, 'month': day.month, 'day': day.day};
  return switch (describeRange(period, range, today)) {
    ReportWhen.last3 => trKey('uiReportsWhenLast3'),
    ReportWhen.last6 => trKey('uiReportsWhenLast6'),
    ReportWhen.thisYear => trKey('uiReportsWhenThisYear'),
    ReportWhen.day => trKey('uiReportsWhenDay', date),
    ReportWhen.dayOfYear => trKey('uiReportsWhenDayOfYear', date),
    ReportWhen.month => trKey('uiReportsWhenMonth', date),
    ReportWhen.monthOfYear => trKey('uiReportsWhenMonthOfYear', date),
    ReportWhen.year => trKey('uiReportsWhenYear', date),
    ReportWhen.range => rangeText(range, today),
  };
}

/// 和哪一段比，例如「上月同期」「10 月」。
String thanText(ReportRange range, ReportComparison comparison, String today) {
  final (:than, :count) = describeComparison(range, comparison, today);
  return switch (than) {
    ReportThan.lastMonthSame => trKey('uiReportsThanLastMonthSame'),
    ReportThan.lastMonth => trKey('uiReportsThanLastMonth'),
    ReportThan.monthSame => trKey('uiReportsThanMonthSame', {'month': count}),
    ReportThan.month => trKey('uiReportsThanMonth', {'month': count}),
    ReportThan.lastYearSame => trKey('uiReportsThanLastYearSame'),
    ReportThan.yearSame => trKey('uiReportsThanYearSame', {'year': count}),
    ReportThan.year => trKey('uiReportsThanYear', {'year': count}),
    ReportThan.months => trKey('uiReportsThanMonths', {'count': count}),
    ReportThan.monthsSame => trKey('uiReportsThanMonthsSame', {'count': count}),
    ReportThan.days => trKey('uiReportsThanDays', {'count': count}),
  };
}

/// `2026/12/24 14:32`，[moment] 已經是帳本時區的時間。
String clockText(DateTime moment) =>
    '${moment.year}/${moment.month}/${moment.day} '
    '${'${moment.hour}'.padLeft(2, '0')}:${'${moment.minute}'.padLeft(2, '0')}';

/// 寫出來是 0 就當作相同，不會出現「多 0」。
bool noChange(num change, String currency) =>
    !formatMoney(change, currency: currency).contains(RegExp('[1-9]'));

/// 「比上月同期多花 3,590」。
String changeText(ReportKind kind, String than, num change, String currency) {
  final words = {
    'than': afterWord(than),
    'amount': planMoney(change.abs(), currency: currency),
  };
  if (noChange(change, currency)) return trKey('uiReportsChangeSame', words);
  final more = change > 0;
  return trKey(switch (kind) {
    ReportKind.expense =>
      more ? 'uiReportsChangeExpenseMore' : 'uiReportsChangeExpenseLess',
    ReportKind.income =>
      more ? 'uiReportsChangeIncomeMore' : 'uiReportsChangeIncomeLess',
  }, words);
}

/// 「多 2,400」「少 300」「相同」。
String deltaText(num change, String currency) => noChange(change, currency)
    ? trKey('uiHomeSpendingSame')
    : trKey(change > 0 ? 'uiReportsMore' : 'uiReportsLess', {
        'amount': planMoney(change.abs(), currency: currency),
      });

/// 結論說的「主要是哪一類」。結論和下面的清單用同一個，才對得起來。
String? reasonOf(ReportView view) {
  final comparison = view.data.comparison, aligned = view.aligned;
  if (comparison == null || aligned == null) return null;
  final change = clean(
    view.data.comparableTotal(view.range, comparison.through) -
        comparison.total,
  );
  return noChange(change, view.currency)
      ? null
      : mainReason(change, categoryMoves(aligned.categories, comparison));
}

String groupName(String name) =>
    name.isEmpty ? trKey('uiHomeUncategorized') : name;

/// 小的分類寫一位小數，才分得出誰多誰少。
String shareText(num share) =>
    '${(share * 100).toStringAsFixed(share < .0995 ? 1 : 0)}%';
