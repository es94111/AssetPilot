import 'package:flutter/widgets.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show planMoney;
import '../plan/plan_words.dart' show frequencyName;
import '../reports/report_words.dart' show fullDay;
import 'calendar_model.dart';

/// 行事曆共用的文字，規則和網頁的 `components/features/calendar/names.ts` 相同。

String _transfer(CalendarEvent event) => trKey(
  event.type == 'transfer_in'
      ? 'uiCalendarTransferIn'
      : 'uiCalendarTransferOut',
);

/// 一個項目的名稱。備註最能認出是哪一筆，沒有才寫分類。
String eventTitle(CalendarEvent event) {
  if (event.kind == CalendarKind.dividend) {
    final stock = event.stock.isEmpty ? event.symbol : event.stock;
    return [
      if (stock.isNotEmpty) stock,
      trKey('featuresCalendarDividend'),
    ].join(' ');
  }
  if (event.note.isNotEmpty) return event.note;
  if (event.isTransfer) return _transfer(event);
  if (event.category.isNotEmpty) return event.category;
  return trKey(event.type == 'income' ? 'uiChartIncome' : 'uiChartExpense');
}

String eventDetail(CalendarEvent event) => [
  if (event.kind == CalendarKind.dividend) ...[
    if (event.stock.isNotEmpty) event.symbol,
    event.note,
  ] else ...[
    if (event.note.isNotEmpty) ...[
      if (event.isTransfer) _transfer(event),
      event.category,
    ],
    event.account,
    if (event.frequency.isNotEmpty) frequencyName(event.frequency),
  ],
].where((text) => text.isNotEmpty).join('・');

/// 報讀軟體念的整格內容。
String speakDay(CalendarDay day, String today) => [
  fullDay(day.date, today) +
      (day.date == today ? ' ${trKey('uiCoreToday')}' : ''),
  if (day.expense > 0) '${trKey('uiChartExpense')} ${_say(day.expense)}',
  if (day.income > 0) '${trKey('uiChartIncome')} ${_say(day.income)}',
  if (day.planned.isNotEmpty)
    trKey(
          day.date.compareTo(today) > 0
              ? 'uiCalendarPlannedCount'
              : 'uiCalendarDueCount',
          {'count': day.planned.length},
        ) +
        (day.plannedExpense > 0 ? ' ${_say(day.plannedExpense)}' : ''),
  if (day.dividends.isNotEmpty)
    trKey('featuresCalendarDividendCount', {'count': day.dividends.length}),
  if (day.events.isEmpty) trKey('uiCalendarNoEvents'),
].join('，');

String _say(num value) =>
    amountsHidden.value ? trKey('uiAppAmountHidden') : planMoney(value);

/// 格子裡的金額：放得下就寫完整，放不下改用萬、億，再放不下就不寫（點了看得到，
/// 報讀也有）。
String? fitMoney(
  num value,
  String sign,
  double room,
  TextStyle style,
  TextScaler scaler,
) {
  final texts = amountsHidden.value
      ? [hiddenAmount]
      : [
          '$sign${formatMoney(value)}',
          '$sign${formatShort(value).replaceAll(' ', '')}',
          if (value >= 1e7) '$sign${(value / 1e8).toStringAsFixed(1)}億',
          if (value >= 1e8) '$sign${(value / 1e8).round()}億',
          if (value >= 1e4 && value < 1e8) '$sign${(value / 1e4).round()}萬',
        ];
  for (final text in texts) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    if (width <= room) return text;
  }
  return null;
}
