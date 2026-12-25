// 行事曆的計算。例子和網頁的 tests/lib/calendarView.test.ts 相同。
import 'package:assetpilot/screens/calendar/calendar_model.dart';
import 'package:assetpilot/screens/calendar/calendar_words.dart';
import 'package:assetpilot/screens/reports/report_model.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

const today = '2026-12-24';

Map<String, dynamic> _event(
  String id,
  String kind,
  String date,
  String type, [
  Map<String, dynamic> more = const {},
]) => {
  'id': id,
  'kind': kind,
  'date': date,
  'type': type,
  'note': '',
  'currency': 'TWD',
  ...more,
};

Map<String, dynamic> _planned(
  String date,
  num amount, [
  Map<String, dynamic> more = const {},
]) => _event('recurring:$date', 'recurring', date, 'expense', {
  'amount': amount,
  'frequency': 'monthly',
  ...more,
});

final data = CalendarData.fromJson({
  'anchor': today,
  'view': 'month',
  'range': {'from': '2026-11-30', 'to': '2027-01-10'},
  'timezone': 'Asia/Taipei',
  'today': today,
  'events': [
    _planned('2026-12-20', 300),
    _planned('2026-12-28', 1200),
    _planned('2026-12-29', 50, {'currency': 'USD', 'id': 'usd'}),
    _planned('2026-12-30', 68500, {'type': 'income', 'id': 'in'}),
    _event('dividend:1', 'dividend', '2026-12-05', 'dividend'),
    _event('transaction:1', 'transaction', '2026-12-05', 'expense', {
      'note': '房租',
      'amount': 900,
    }),
    _event('transaction:2', 'transaction', '2026-12-31', 'expense', {
      'note': '跨年',
      'amount': 400,
    }),
  ],
  'dailyTotals': {
    '2026-11-30': {'income': 0, 'expense': 9999},
    '2026-12-05': {'income': 100, 'expense': 900},
    '2026-12-06': {'income': 0, 'expense': 10},
    '2026-12-31': {'income': 0, 'expense': 400},
  },
});

bool inside(String date) => calendarInside(date, today, CalendarView.month);
final days = buildDays(calendarDates(today, CalendarView.month), data, inside);
CalendarDay on(String date) => days.firstWhere((day) => day.date == date);

void main() {
  test('每天的項目照交易、股利、固定收支排，深淺只看這個月', () {
    expect(on('2026-12-05').events.map((event) => event.kind), [
      CalendarKind.transaction,
      CalendarKind.dividend,
    ]);
    expect(on('2026-12-05').level, 5);
    expect(days.first.level, 0, reason: '別的月份花再多也不影響這個月的深淺');
    expect(days.first.expense, 9999, reason: '金額照樣看得到');
  });

  test('已經花的和預計的分開算，外幣的固定收支不直接相加', () {
    final totals = summarize(days.where((day) => inside(day.date)), today);
    expect(totals.expense, 910);
    expect(totals.income, 100);
    expect(totals.ahead, (count: 3, amount: 1600, foreign: 1));
    expect(totals.aheadIncome, (count: 1, amount: 68500, foreign: 0));
    expect(totals.due, 1, reason: '到期了還沒入帳');
    expect(on('2026-12-29').plannedExpense, 0);
  });

  test('月曆只畫有這個月的那幾週，從星期一開始', () {
    int month(String anchor) =>
        calendarDates(anchor, CalendarView.month).length;
    expect(month('2026-12-05'), 35);
    expect(month('2026-02-05'), 35);
    expect(month('2027-02-05'), 28);
    expect(month('2026-08-05'), 42);
    for (final date in ['2026-12-05', '2026-08-31', '2027-02-01']) {
      for (final view in CalendarView.values) {
        final dates = calendarDates(date, view);
        expect(dayOf(dates.first).weekday, DateTime.monday);
        expect(dates, contains(date));
      }
    }
  });

  test('同一段期間裡換日子不必重讀；換到前後一段時選今天或第一天', () {
    const month = CalendarView.month, week = CalendarView.week;
    expect(anchorOf('2026-12-05', month, today), today);
    expect(anchorOf('2026-11-20', month, today), '2026-11-01');
    expect(anchorOf('2026-12-27', week, today), today);
    expect(anchorOf('2026-12-28', week, today), '2026-12-28');
    expect(firstDay('2026-12-01', month, today), today);
    expect(firstDay('2026-11-01', month, today), '2026-11-01');
    expect(firstDay('2026-12-17', week, today), '2026-12-14');
    expect(shiftAnchor(today, month, 1), '2027-01-01');
    expect(shiftAnchor(today, week, -1), '2026-12-17');
  });

  test('深淺依排名分五級，相同的金額同一級', () {
    expect(rankLevels([0, 10, 20, 30, 40, 9000]), [0, 1, 2, 3, 4, 5]);
    expect(rankLevels([100, 100, 100]), [3, 3, 3]);
    expect(rankLevels([0, 0]), [0, 0]);
    expect(rankLevels([500]), [3], reason: '只有一天時不算特別多');
  });

  test('格子放不下時改用萬，再放不下就不寫', () {
    const style = TextStyle(fontSize: 10);
    String? fit(num value, double room) =>
        fitMoney(value, '−', room, style, TextScaler.noScaling);
    // 測試字型每個字都是 10 寬。
    expect(fit(15800, 70), '−15,800');
    expect(fit(15800, 60), '−1.6萬');
    expect(fit(15800, 30), '−2萬');
    expect(fit(15800, 20), null);
    expect(fit(170, 40), '−170');
    expect(fit(123456789, 60), '−1.23億');
    expect(fit(123456789, 50), '−1.2億');
  });

  test('名稱先用備註，再用分類；轉帳與股利有自己的寫法', () {
    CalendarEvent event(Map<String, dynamic> json) => CalendarEvent.fromJson(
      _event('x', 'transaction', today, 'expense', json),
    )!;
    expect(eventTitle(event({'note': '房租', 'categoryName': '居住'})), '房租');
    expect(eventDetail(event({'note': '房租', 'categoryName': '居住'})), '居住');
    expect(eventTitle(event({'categoryName': '居住'})), '居住');
    expect(eventTitle(event({'categoryName': null})), '支出');
    expect(eventTitle(event({'type': 'transfer_in'})), '轉入');
    expect(
      eventDetail(
        event({'type': 'transfer_out', 'note': '儲蓄', 'accountName': '錢包'}),
      ),
      '轉出・錢包',
    );
    final stock = event({
      'kind': 'dividend',
      'type': 'dividend',
      'stockSymbol': '0050',
      'stockName': '元大台灣50',
      'note': '第四季',
    });
    expect(eventTitle(stock), '元大台灣50 股利');
    expect(eventDetail(stock), '0050・第四季');
  });
}
