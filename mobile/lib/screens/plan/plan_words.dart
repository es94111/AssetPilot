import '../../l10n.dart';
import '../../models.dart';
import 'plan_dates.dart';

/// 日期的寫法。和 [today] 同一年就不寫年份。
String planDay(DateTime day, DateTime today) => trKey(
  day.year == today.year ? 'uiAppPlanDay' : 'uiAppPlanDayYear',
  {'year': day.year, 'month': day.month, 'day': day.day},
);

/// 快到的日期。十個月內不會弄錯是哪一年，跨年也不寫年份，一行才放得下。
String planSoon(DateTime day, DateTime today) {
  final days = daysBetween(today, day);
  return planDay(day, days >= 0 && days <= 300 ? day : today);
}

String planMonth(DateTime day, DateTime today) => trKey(
  day.year == today.year ? 'uiAppPlanMonth' : 'uiAppPlanMonthYear',
  {'year': day.year, 'month': day.month},
);

/// 今天、明天、3 天後；過去的寫 3 天前。
String planAway(DateTime day, DateTime today) =>
    switch (daysBetween(today, day)) {
      0 => trKey('featuresCalendarToday'),
      1 => trKey('uiAppHomeTomorrow'),
      final days when days > 0 => trKey('uiAppHomeInDays', {'days': days}),
      final days => trKey('uiAppPlanDaysAgo', {'days': -days}),
    };

String planWeekday(DateTime day) =>
    trKey('uiAppWeekdays').split(',')[day.weekday - 1];

String frequencyName(String frequency) => switch (frequency) {
  'daily' => trKey('featuresRecurringFrequencyLabelsDaily'),
  'weekly' => trKey('featuresRecurringFrequencyLabelsWeekly'),
  'yearly' => trKey('featuresRecurringFrequencyLabelsYearly'),
  _ => trKey('featuresRecurringFrequencyLabelsMonthly'),
};

/// 固定收支的名稱：自己寫的名稱，沒有時用分類。和首頁「即將發生」相同。
String recurringName(Recurring item, Category? category) =>
    item.note.trim().isNotEmpty
    ? item.note.trim()
    : category?.name ?? trKey('uiAppPlanUnnamed');

/// 列表的金額是台幣，外幣的用原幣。舊的伺服器只有台幣整數，換回來會差一點點。
num originalAmount(Recurring item) {
  if (item.originalAmount case final amount?) return amount;
  final rate = num.tryParse(item.fxRate) ?? 1;
  if (item.currency == 'TWD' || rate <= 0) return item.amount;
  return (item.amount / rate * 100).round() / 100;
}
