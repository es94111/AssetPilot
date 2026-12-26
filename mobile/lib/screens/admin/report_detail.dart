import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/admin_service_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanFact;
import '../reports/schedule_words.dart' show sendWhat;
import '../settings/confirm_dialog.dart';
import '../settings/settings_act.dart';
import '../settings/settings_parts.dart';
import '../settings/settings_words.dart';
import 'admin_attention.dart' show Json, adminMs;
import 'admin_parts.dart';
import 'report_words.dart';
import 'reports_section.dart' show ReportBook;
import 'service_parts.dart';

/// 正在寄或剛寄完的是哪一份。面板關掉再打開，還看得到它的結果。
String _sendingId = '';

/// 一份報表寄送的明細，和可以做的事。
class ReportDetail extends StatefulWidget {
  const ReportDetail({
    super.key,
    required this.page,
    required this.book,
    required this.id,
    required this.canWrite,
  });

  /// 打開面板的那一頁。面板先關掉時，結果改在頁面上說。
  final BuildContext page;
  final ReportBook book;
  final String id;
  final bool canWrite;

  @override
  State<ReportDetail> createState() => _ReportDetailState();
}

class _ReportDetailState extends State<ReportDetail> {
  final _api = ApiClient.instance;
  final _act = Act();

  @override
  void dispose() {
    _act.dispose();
    super.dispose();
  }

  Future<void> _reload() => widget.book.schedules.load();

  Future<void> _change(Json body, String done) async {
    final page = widget.page;
    final ok = await _act.run(
      () async {
        try {
          await _api.adminUpdateReportSchedule(widget.id, body);
        } on ApiException catch (error) {
          // 別處刪掉了，清單也要跟著變。
          if (error.statusCode == 404) unawaited(_reload());
          rethrow;
        }
        // 讀到新的狀態以後才能再按，不會照舊的狀態又改回去。
        await _reload();
      },
      unsure: trKey('uiAdminActUnsure'),
      onUnsure: _reload,
    );
    if (!page.mounted) return;
    if (ok) {
      apToast(page, done);
    } else if (!mounted && _act.problem != null) {
      apToast(page, _act.problem!.text, kind: ApToastKind.error);
    }
  }

  Future<void> _send(Json item) async {
    final email = widget.book.who(item), page = widget.page;
    final confirmed = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiAppAdminReportAsk'),
        name: email,
        detail: reportWhen(item),
        effects: [
          sendWhat('${item['freq']}'),
          trKey(
            item['freq'] == 'monthly'
                ? 'uiAppSendTestMonth'
                : 'uiAppSendTestBody',
          ),
        ],
        action: trKey('uiAppSendTestGo'),
        danger: false,
        run: () async {},
      ),
    );
    if (!confirmed || AdminJob.report.running) return;
    _sendingId = widget.id;
    _act.clear();
    await AdminJob.report.start(() async {
      try {
        return _result(await _api.adminSendReport(widget.id), email);
      } catch (error) {
        return mailProblem(error);
      }
    });
    if (!page.mounted) return;
    unawaited(_reload());
    final result = AdminJob.report.result;
    if (!mounted && result != null) {
      apToast(
        page,
        result.text,
        kind: result.kind == NoticeKind.good
            ? ApToastKind.success
            : ApToastKind.error,
      );
    }
  }

  static JobResult _result(Json reply, String email) {
    final channels = [
      for (final channel in reply['channels'] as List? ?? const []) '$channel',
    ].join('、');
    final vars = {
      'detail': channels.isEmpty ? '${reply['reason'] ?? ''}' : channels,
      'email': email,
    };
    return switch (reply['status']) {
      'completed' => (
        kind: NoticeKind.good,
        text: trKey('uiAdminReportsResultSent', vars),
      ),
      'partial' => (
        kind: NoticeKind.warn,
        text: trKey('uiAdminReportsResultPartly', vars),
      ),
      'failed' => (
        kind: NoticeKind.bad,
        text: trKey('uiAdminReportsResultFailed', vars),
      ),
      'already_running' => (
        kind: NoticeKind.warn,
        text: trKey('uiAdminReportsResultSending'),
      ),
      'not_found' => (
        kind: NoticeKind.bad,
        text: trKey('uiAdminReportsResultMissing'),
      ),
      'disabled' => (
        kind: NoticeKind.warn,
        text: trKey('uiAdminReportsResultDisabled'),
      ),
      // 看不懂的回應不能說沒有寄。
      null => (kind: NoticeKind.warn, text: trKey('uiAppSendTestUnsure')),
      _ => (
        kind: NoticeKind.warn,
        text: trKey('uiAdminReportsResultSkipped', vars),
      ),
    };
  }

  Future<void> _delete(Json item) async {
    final page = widget.page;
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiAdminReportsDeleteAsk'),
        name: widget.book.who(item),
        detail: '${reportWhen(item)}\n${trKey('uiPlanNoUndo')}',
        effects: [
          trKey('uiAdminReportsDeleteStop'),
          trKey('uiAdminReportsDeleteKeep'),
        ],
        action: trKey('uiAdminReportsDeleteGo'),
        run: () => goneIsDone(() => _api.adminDeleteReportSchedule(widget.id)),
        unsure: trKey('uiAdminActUnsure'),
        onUnsure: _reload,
      ),
    );
    if (!done) return;
    if (mounted) apClose(context);
    if (!page.mounted) return;
    apToast(page, trKey('uiAdminReportsDeleted'));
    unawaited(_reload());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.book.changes, _act, AdminJob.report]),
    builder: (context, _) {
      final item = widget.book.find(widget.id);
      return PopScope(
        canPop: !_act.busy,
        child: ApSheet(
          title: item == null
              ? trKey('uiAdminSectionsReports')
              : widget.book.who(item),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: item == null
                  ? [SettingNotice(trKey('uiAdminReportsResultMissing'))]
                  : _content(item),
            ),
          ),
        ),
      );
    },
  );

  List<Widget> _content(Json item) {
    final p = context.ap;
    final job = AdminJob.report;
    final mine = _sendingId == widget.id;
    final sending = job.running && mine;
    final email = item['notifyEmail'] == true, on = item['enabled'] == true;
    final busy = _act.busy || job.running;
    return [
      Text(reportWhen(item), style: ApType.section),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlanFact(trKey('uiAdminReportsState'), Text(reportState(item))),
          if (item['lastRun'] case final num at when at > 0)
            PlanFact(
              trKey('uiAdminReportsLastAt'),
              Text(whenWords(adminMs(item['lastRun']))),
            ),
          PlanFact(
            trKey('uiAdminReportsLastResult'),
            Text(
              reportLast(item),
              style: reportFailed(item) ? TextStyle(color: p.danger) : null,
            ),
          ),
        ],
      ),
      Text(
        trKey(
          item['freq'] == 'monthly'
              ? 'uiAdminReportsMonthlyNote'
              : 'uiAdminReportsZoneNote',
        ),
        style: ApType.sub.copyWith(color: p.text2),
      ),
      if (sending)
        Semantics(
          liveRegion: true,
          child: Text(trKey('uiAdminEmailSending'), style: ApType.body),
        ),
      if (mine && job.result != null)
        SettingNotice(job.result!.text, kind: job.result!.kind, live: true),
      if (_act.problem case final problem?) ProblemNotice(problem),
      if (widget.canWrite) ...[
        if (email && on && !widget.book.noMail)
          ApButton(
            label: trKey('uiAdminReportsSendNow'),
            icon: ApIcons.send,
            large: true,
            busy: sending,
            onPressed: busy ? null : () => _send(item),
          ),
        ApButton.outline(
          label: trKey(
            !email
                ? 'uiAdminReportsUseEmail'
                : on
                ? 'uiRecurringPause'
                : 'uiRecurringResume',
          ),
          large: true,
          busy: _act.busy,
          onPressed: busy
              ? null
              : () => email
                    ? _change(
                        {'enabled': !on},
                        trKey(
                          on
                              ? 'uiAdminReportsNowPaused'
                              : 'uiAdminReportsNowOn',
                        ),
                      )
                    : _change({
                        'notifyEmail': true,
                      }, trKey('uiAdminReportsNowEmail')),
        ),
        ApButton.danger(
          label: trKey('uiPlanDelete'),
          large: true,
          onPressed: busy ? null : () => _delete(item),
        ),
      ],
    ];
  }
}
