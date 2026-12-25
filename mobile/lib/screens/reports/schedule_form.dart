import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../ledger_screen.dart' show LedgerOption;
import '../plan/plan_form.dart';
import '../plan/plan_save.dart';
import '../plan/plan_widgets.dart';
import 'schedule_source.dart';
import 'schedule_time.dart';
import 'schedule_words.dart';

/// 新增或修改一個定期寄送。
class ScheduleFormScreen extends StatefulWidget {
  const ScheduleFormScreen({
    super.key,
    required this.book,
    this.existing,
    this.freq = 'monthly',
  });

  final ScheduleBook book;
  final ReportSchedule? existing;

  /// 新增時先選好哪一種。
  final String freq;

  @override
  State<ScheduleFormScreen> createState() => _ScheduleFormScreenState();
}

class _ScheduleFormScreenState extends State<ScheduleFormScreen>
    with PlanSaving<ScheduleFormScreen, ReportSchedule> {
  final _ledgerKey = GlobalKey();
  late ReportSchedule _value;
  late Map<String, dynamic> _opened;

  /// 使用者看到的那一版。
  late ReportSchedule? _seen = widget.existing;
  bool _tried = false;

  late final _create = PlanCreate<ReportSchedule>(
    list: listSchedules,
    idOf: (item) => item.id,
    same: (item, body) => item.same(body),
  );

  bool get _isNew => widget.existing == null;

  @override
  void initState() {
    super.initState();
    _value = widget.existing ?? _fresh();
    _opened = _value.settings;
  }

  /// 每週一或每月 1 日早上 9 點，寄現在這本帳；只能查看時改寄個人帳本。
  ReportSchedule _fresh() {
    final sendable = widget.book.sendable;
    LedgerOption? pick(bool Function(LedgerOption ledger) test) =>
        sendable.where(test).firstOrNull;
    final target =
        pick((option) => option.id == ledger.id) ??
        pick((option) => option.isPersonal) ??
        sendable.firstOrNull;
    return ReportSchedule(
      id: '',
      ledgerId: target?.id ?? '',
      freq: widget.freq,
      hour: 9,
      minute: 0,
      weekday: 1,
      dayOfMonth: 1,
      enabled: true,
      notifyEmail: true,
      lastRun: 0,
    );
  }

  void _set({
    String? ledgerId,
    String? freq,
    ({int hour, int minute})? time,
    int? weekday,
    int? dayOfMonth,
    bool? enabled,
  }) => setState(
    () => _value = ReportSchedule(
      id: _value.id,
      ledgerId: ledgerId ?? _value.ledgerId,
      freq: freq ?? _value.freq,
      hour: time?.hour ?? _value.hour,
      minute: time?.minute ?? _value.minute,
      weekday: weekday ?? _value.weekday,
      dayOfMonth: dayOfMonth ?? _value.dayOfMonth,
      enabled: enabled ?? _value.enabled,
      notifyEmail: _value.notifyEmail,
      lastRun: _value.lastRun,
      lastSummary: _value.lastSummary,
    ),
  );

  LedgerOption? get _ledger => widget.book.sendable
      .where((option) => option.id == _value.ledgerId)
      .firstOrNull;

  Future<void> _save() async {
    if (_ledger == null) {
      setState(() => _tried = true);
      return reveal(_ledgerKey);
    }
    // 現在只有 Email 一種寄法，以前用別的方式寄的也一起換過來。
    final body = {..._value.settings, 'notifyEmail': true};
    await submit(
      () => _seen == null
          ? _create.run(
              body,
              post: () => ledger.api.createReportSchedule(body),
              put: (id) => ledger.api.updateReportSchedule(id, body),
            )
          : planUpdate(
              scheduleTable,
              _seen!,
              body,
              onConflict: (latest) => theirs = _seen = latest,
            ),
      done: () => _value.enabled
          ? trKey('uiAppSendSaved', {'when': sendWhen(_value)})
          : trKey('uiAppSendSavedOff'),
    );
  }

  Future<void> _delete() async {
    final confirmed = await apConfirm(
      context,
      title: trKey('uiAppSendDelete', {'when': sendWhen(widget.existing!)}),
      message: trKey('uiAppSendDeleteBody'),
      confirmLabel: trKey('commonDelete'),
      danger: true,
    );
    if (!confirmed || !mounted) return;
    await submit(() async {
      await planDelete(scheduleTable, widget.existing!);
      return PlanSaved.saved;
    }, done: () => trKey('uiAppSendDeleted'));
  }

  String _ledgerName(ReportSchedule item) =>
      widget.book.ledger(item.ledgerId)?.displayName ?? '—';

  String _switchText(bool on) =>
      trKey(on ? 'uiAppSendStateOn' : 'uiAppSendStateOff');

  List<PlanDifference> _differences(ReportSchedule latest) => [
    (
      label: trKey('uiAppSendLedger'),
      theirs: _ledgerName(latest),
      mine: _ledgerName(_value),
    ),
    (
      label: trKey('uiAppSendHowOften'),
      theirs: sendWhen(latest),
      mine: sendWhen(_value),
    ),
    (
      label: trKey('uiAppSendOn'),
      theirs: _switchText(latest.enabled),
      mine: _switchText(_value.enabled),
    ),
  ].where((row) => row.theirs != row.mine).toList();

  Future<void> _pickLedger() async {
    final picked = await apPickOption<String>(
      context,
      title: trKey('uiAppSendLedger'),
      value: _value.ledgerId,
      options: [
        for (final option in widget.book.sendable)
          ApOption(option.id, option.displayName, detail: option.roleLabel),
      ],
    );
    if (picked != null && mounted) _set(ledgerId: picked.value);
  }

  Future<void> _pickDay() async {
    final weekly = _value.freq == 'weekly';
    final picked = await apPickOption<int>(
      context,
      title: trKey('uiAppSendDay'),
      value: weekly ? _value.weekday : _value.dayOfMonth,
      options: weekly
          ? [
              for (final day in const [1, 2, 3, 4, 5, 6, 0])
                ApOption(day, weekdayName(day)),
            ]
          : [
              for (var day = 1; day <= 28; day++)
                ApOption(day, trKey('mobileDynamicDayOfMonth', {'day': day})),
              ApOption(0, trKey('mobileLegacyLastDayOfEachMonth')),
            ],
    );
    if (picked == null || !mounted) return;
    weekly ? _set(weekday: picked.value) : _set(dayOfMonth: picked.value);
  }

  Future<void> _pickTime() async {
    final time = await pickClock(
      context,
      title: trKey('uiAppSendTime'),
      hour: _value.hour,
      minute: _value.minute,
    );
    if (time != null && mounted) _set(time: time);
  }

  @override
  Widget build(BuildContext context) {
    final lost = _ledger == null;
    return PlanForm(
      title: trKey(_isNew ? 'uiAppSendAdd' : 'uiAppSendEdit'),
      saveLabel: saveLabel(_isNew),
      onSave: _save,
      busy: busy,
      dirty: () => !_value.same(_opened),
      error: error,
      onDelete: _isNew ? null : () => unawaited(_delete()),
      children: [
        if (theirs case final latest?)
          PlanConflict(
            differences: _differences(latest),
            onTheirs: () => setState(() {
              _value = latest;
              _opened = latest.settings;
              theirs = null;
              error = null;
            }),
          ),
        ApFieldFrame(
          label: trKey('uiAppSendHowOften'),
          helper: sendWhat(_value.freq),
          child: ApSegmented<String>(
            options: [
              ('daily', trKey('featuresRecurringFrequencyLabelsDaily')),
              ('weekly', trKey('featuresRecurringFrequencyLabelsWeekly')),
              ('monthly', trKey('featuresRecurringFrequencyLabelsMonthly')),
            ],
            value: _value.freq,
            onChanged: (freq) => _set(freq: freq),
          ),
        ),
        if (_value.freq != 'daily')
          PlanPick(
            label: trKey('uiAppSendDay'),
            value: _value.freq == 'weekly'
                ? weekdayName(_value.weekday)
                : _value.dayOfMonth == 0
                ? trKey('mobileLegacyLastDayOfEachMonth')
                : trKey('mobileDynamicDayOfMonth', {'day': _value.dayOfMonth}),
            onTap: _pickDay,
          ),
        PlanPick(
          label: trKey('uiAppSendTime'),
          value: clockText(_value.hour, _value.minute),
          icon: ApIcons.clock,
          helper: trKey('uiAppSendTimeHint'),
          onTap: _pickTime,
        ),
        // 只有一本帳時不用選。
        if (widget.book.sendable.length > 1 || lost)
          PlanPick(
            key: _ledgerKey,
            label: trKey('uiAppSendLedger'),
            value: _ledger?.displayName,
            onTap: _pickLedger,
            error: lost && (_tried || !_isNew)
                ? trKey('uiAppSendLedgerLost')
                : null,
          ),
        if (!_isNew)
          ApCard(
            padding: EdgeInsets.zero,
            child: ApSwitchRow(
              title: trKey('uiAppSendOn'),
              subtitle: trKey('uiAppSendOnHint'),
              value: _value.enabled,
              onChanged: (on) => _set(enabled: on),
            ),
          ),
      ],
    );
  }
}
