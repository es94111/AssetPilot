import '../../l10n.dart';
import 'invest_text.dart';
import 'recurring_plan.dart';

String frequencyName(PlanFrequency frequency) => trKey(switch (frequency) {
  PlanFrequency.daily => 'featuresStocksSettingsFrequencyLabelsDaily',
  PlanFrequency.weekly => 'featuresStocksSettingsFrequencyLabelsWeekly',
  PlanFrequency.monthly => 'featuresStocksSettingsFrequencyLabelsMonthly',
  PlanFrequency.yearly => 'featuresStocksSettingsFrequencyLabelsYearly',
});

/// `每月 16 日`、`每週三`、`每年 1/6`。
String planSchedule(PlanFrequency frequency, DateTime start) =>
    switch (frequency) {
      PlanFrequency.daily => investText('EveryDay'),
      PlanFrequency.weekly => investText('EveryWeek', {
        'day': investText('Weekday${start.weekday}'),
      }),
      PlanFrequency.monthly => investText('EveryMonth', {'day': start.day}),
      PlanFrequency.yearly => investText('EveryYear', {
        'date': '${start.month}/${start.day}',
      }),
    };

/// 今天以前還有幾期沒處理，伺服器會一次補買。
int missedPeriods({
  required String lastGenerated,
  required String startDate,
  required PlanFrequency frequency,
  required DateTime today,
}) {
  var count = 0;
  var last = lastGenerated;
  while (count < 999) {
    final next = nextPlanDate(
      lastGenerated: last,
      startDate: startDate,
      frequency: frequency,
    );
    if (next == null || !next.isBefore(today)) break;
    count++;
    last = ymd(next);
  }
  return count;
}
