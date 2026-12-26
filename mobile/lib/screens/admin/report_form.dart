import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';

import '../../api/admin_service_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../offline/offline_draft_core.dart' show newClientRef;
import '../../ui/ui.dart';
import '../add/plain_error.dart' show AddRefusal;
import '../plan/plan_save.dart' show planUncertain;
import '../plan/plan_widgets.dart' show PlanPick;
import '../reports/schedule_time.dart';
import '../reports/schedule_words.dart' show clockText;
import '../settings/edit_sheet.dart';
import '../settings/settings_parts.dart';
import 'admin_attention.dart' show Json;
import 'report_words.dart';
import 'reports_section.dart' show ReportBook;

/// 新增一份報表寄送。
class ReportForm extends StatefulWidget {
  const ReportForm({
    super.key,
    required this.page,
    required this.book,
    required this.onSaved,
  });

  final BuildContext page;
  final ReportBook book;
  final VoidCallback onSaved;

  @override
  State<ReportForm> createState() => _ReportFormState();
}

class _ReportFormState extends State<ReportForm> {
  late String _userId = '${widget.book.users.data!.firstOrNull?['id'] ?? ''}';
  String _freq = 'daily';
  int _hour = 9, _minute = 0, _weekday = 1, _day = 1;

  /// 送出過、但不知道結果的內容，和那時清單上有的。
  final _unsure = <Json>[];
  late Set<Object?> _known;

  /// 同樣的內容再送一次用同一個識別碼，伺服器才認得出是同一份。
  final _refs = <(Json, String)>[];

  Json get _body => {
    'userId': _userId,
    'freq': _freq,
    'hour': _hour,
    'minute': _minute,
    'weekday': _weekday,
    'dayOfMonth': _day,
  };

  bool get _twin =>
      widget.book.schedules.data?.any((item) => sameReport(item, _body)) ??
      false;

  String _refOf(Json body) {
    for (final (sent, ref) in _refs) {
      if (mapEquals(sent, body)) return ref;
    }
    final ref = newClientRef(Random.secure());
    _refs.add((body, ref));
    return ref;
  }

  /// 上一次沒收到回應的，其實可能已經存好了。改了內容再送會變成兩份，所以先看清單。
  Future<bool> _landed(Json body) async {
    final rows = await ApiClient.instance.adminReportSchedules();
    for (final row in rows.cast<Map>()) {
      final item = row.cast<String, dynamic>();
      if (_known.contains(item['id'])) continue;
      if (!_unsure.any((sent) => sameReport(item, sent))) continue;
      if (sameReport(item, body)) return true;
      _known.add(item['id']);
      unawaited(widget.book.schedules.load());
      throw AddRefusal(
        trKey('uiAppAdminReportEarlier', {'when': reportWhen(item)}),
      );
    }
    return false;
  }

  Future<void> _save() async {
    final body = _body;
    if (_unsure.isEmpty) {
      _known = {
        for (final item in widget.book.schedules.data ?? const <Json>[])
          item['id'],
      };
    } else if (await _landed(body)) {
      return;
    }
    try {
      await ApiClient.instance.adminAddReportSchedule({
        ...body,
        'clientRef': _refOf(body),
      });
    } catch (error) {
      if (planUncertain(error)) _unsure.add(body);
      rethrow;
    }
  }

  Future<void> _pickTime() async {
    final time = await pickClock(
      context,
      title: trKey('uiAdminReportsTime'),
      hour: _hour,
      minute: _minute,
    );
    if (time == null || !mounted) return;
    setState(() {
      _hour = time.hour;
      _minute = time.minute;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.book.schedules,
    builder: (context, _) {
      final twin = _twin, when = reportWhen(_body);
      return EditSheet(
        page: widget.page,
        title: trKey('uiAdminReportsAdd'),
        hint: trKey('uiAdminReportsAddHint'),
        submitLabel: trKey('uiPlanSave'),
        valid: () => _userId.isNotEmpty && !_twin,
        save: _save,
        onSaved: widget.onSaved,
        unsure: trKey('uiAdminActUnsure'),
        onUnsure: widget.book.schedules.load,
        children: [
          ApSelect<String>(
            label: trKey('uiAdminReportsTo'),
            value: _userId,
            onChanged: (id) => setState(() => _userId = id),
            options: [
              for (final user in widget.book.users.data!)
                ApOption(
                  '${user['id']}',
                  ReportBook.userLabel(user),
                  detail: '${user['displayName'] ?? ''}'.isEmpty
                      ? null
                      : '${user['displayName']}',
                ),
            ],
          ),
          ApFieldFrame(
            label: trKey('uiAdminReportsOften'),
            child: ApSegmented<String>(
              options: [
                ('daily', trKey('uiAdminReportsFreqDaily')),
                ('weekly', trKey('uiAdminReportsFreqWeekly')),
                ('monthly', trKey('uiAdminReportsFreqMonthly')),
              ],
              value: _freq,
              onChanged: (freq) => setState(() => _freq = freq),
            ),
          ),
          if (_freq == 'weekly')
            ApSelect<int>(
              label: trKey('uiAdminReportsWeekday'),
              value: _weekday,
              onChanged: (day) => setState(() => _weekday = day),
              options: [
                // 一週從星期一開始。
                for (final day in const [1, 2, 3, 4, 5, 6, 0])
                  ApOption(day, reportWeekday(day)),
              ],
            ),
          if (_freq == 'monthly')
            ApSelect<int>(
              label: trKey('uiAdminReportsDay'),
              value: _day,
              onChanged: (day) => setState(() => _day = day),
              options: [
                for (var day = 1; day <= 28; day++)
                  ApOption(day, trKey('uiAdminReportsDayOf', {'day': day})),
                ApOption(0, trKey('uiAdminReportsLastDay')),
              ],
            ),
          PlanPick(
            label: trKey('uiAdminReportsTime'),
            value: clockText(_hour, _minute),
            icon: ApIcons.clock,
            helper: trKey(
              _freq == 'monthly'
                  ? 'uiAdminReportsMonthlyNote'
                  : 'uiAdminReportsZoneNote',
            ),
            onTap: _pickTime,
          ),
          SettingNotice(
            trKey(twin ? 'uiAdminReportsTwin' : 'uiAdminReportsPreview', {
              'when': when,
            }),
            kind: twin ? NoticeKind.warn : NoticeKind.info,
            live: true,
          ),
        ],
      );
    },
  );
}
