import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../api_client.dart';
import '../plan/plan_source.dart';
import '../reports/report_model.dart' show isoDay;
import '../transactions/tx_filter.dart' show txToday;
import 'calendar_model.dart';

/// 一次讀到的一段，連同它是哪一段。
@immutable
class CalendarPage {
  const CalendarPage(this.anchor, this.view, this.data);

  final String anchor;
  final CalendarView view;
  final CalendarData data;
}

class CalendarSource extends PlanSource<CalendarPage> {
  CalendarView _view = CalendarView.month;

  /// 選到的那天。null 是今天，過了午夜會跟著換。
  String? _day;

  String get today => isoDay(txToday());
  CalendarView get view => _view;
  String get day => _day ?? today;
  String get anchor => anchorOf(day, _view, today);

  /// 讀好的這一段；正在換到別的月份時是 null。
  CalendarData? get current =>
      data?.anchor == anchor && data?.view == _view ? data!.data : null;

  bool inside(String date) => calendarInside(date, anchor, _view);

  List<CalendarDay> get days =>
      buildDays(calendarDates(anchor, _view), current, inside);

  void show({String? day, CalendarView? view}) {
    final before = (anchor, _view);
    if (day != null) _day = day == today ? null : day;
    _view = view ?? _view;
    if ((anchor, _view) == before) return changed();
    error = null;
    unawaited(load());
  }

  void move(int direction) =>
      show(day: firstDay(shiftAnchor(anchor, _view, direction), _view, today));

  Future<CalendarData> _read(String date, CalendarView view) async =>
      CalendarData.fromJson(await api.calendar(date: date, view: view.name));

  @override
  Future<CalendarPage> fetch() async {
    final anchor = this.anchor, view = _view;
    final dates = calendarDates(anchor, view);
    try {
      var data = await _read(anchor, view);
      // 舊的伺服器從星期日開始算，頭尾會少幾天，用那一週補上。
      for (final date in [dates.first, dates.last]) {
        if (date.compareTo(data.from) < 0 || date.compareTo(data.to) > 0) {
          data = data.join(await _read(date, CalendarView.week));
        }
      }
      return CalendarPage(anchor, view, data);
    } on ApiException catch (e) {
      // 沒有權限或帳本已經不在，之前的內容也不能再看。
      if (const [401, 403, 404].contains(e.statusCode)) data = null;
      rethrow;
    }
  }
}
