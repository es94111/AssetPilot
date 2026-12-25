import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../models.dart';
import '../ui/ui.dart';
import 'plan/plan_form.dart';
import 'plan/plan_save.dart';
import 'plan/plan_widgets.dart';
import 'reports/schedule_form.dart';
import 'reports/schedule_source.dart';
import 'reports/schedule_words.dart';

/// 定期寄送報表：哪些會寄、寄給誰、上次有沒有寄成，也能馬上寄一封看看。
class ReportScheduleScreen extends StatefulWidget {
  const ReportScheduleScreen({super.key});

  @override
  State<ReportScheduleScreen> createState() => _ReportScheduleScreenState();
}

class _ReportScheduleScreenState extends State<ReportScheduleScreen> {
  final _source = ScheduleSource();

  /// 剛按下、還在存的開關。
  final _switching = <String, bool>{};

  /// 正在寄測試信的那一個。
  String? _sending;

  @override
  void initState() {
    super.initState();
    // 頂欄也看這份資料，要在第一次排版之前就開始讀。
    _source.start();
  }

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  void _say(String text, {bool failed = false}) {
    if (!mounted) return;
    apToast(
      context,
      text,
      kind: failed ? ApToastKind.error : ApToastKind.success,
    );
  }

  Future<void> _open(
    ScheduleBook book, {
    ReportSchedule? existing,
    String freq = 'monthly',
  }) async {
    final message = await Navigator.of(context, rootNavigator: true)
        .push<String>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) =>
                ScheduleFormScreen(book: book, existing: existing, freq: freq),
          ),
        );
    if (message == null || !mounted) return;
    _say(message);
    await _source.load();
  }

  Future<void> _toggle(ReportSchedule item, bool on) async {
    if (_switching.containsKey(item.id)) return;
    setState(() => _switching[item.id] = on);
    Object? problem;
    try {
      await ApiClient.instance.updateReportSchedule(item.id, {
        'enabled': on,
        if (on) 'notifyEmail': true,
      });
    } catch (error) {
      problem = error;
    }
    // 沒收到回應時，看帳上的才知道有沒有改到。
    await _source.load();
    if (!mounted) return;
    setState(() => _switching.remove(item.id));
    final now = _source.error != null
        ? null
        : _source.data?.schedules.where((s) => s.id == item.id).firstOrNull;
    if (problem == null || now?.enabled == on) {
      return _say(
        on
            ? trKey('uiAppSendTurnedOn', {'when': sendWhen(item)})
            : trKey('uiAppSendTurnedOff'),
      );
    }
    _say(
      planUncertain(problem)
          ? trKey('uiAppSendNotChanged')
          : planSaveError(problem),
      failed: true,
    );
  }

  Future<void> _test(ScheduleBook book, ReportSchedule item) async {
    if (_sending != null) return;
    final email = book.user?.email ?? '';
    final confirmed = await apConfirm(
      context,
      title: email.isEmpty
          ? trKey('uiAppSendTestToYou')
          : trKey('uiAppSendTestTo', {'email': email}),
      message: trKey(
        item.freq == 'monthly' ? 'uiAppSendTestMonth' : 'uiAppSendTestBody',
      ),
      confirmLabel: trKey('uiAppSendTestGo'),
    );
    if (!confirmed || !mounted) return;
    setState(() => _sending = item.id);
    String text;
    var failed = true;
    try {
      final result = await ApiClient.instance.runReportSchedule(item.id);
      switch (result['status']) {
        case 'completed':
          text = trKey('uiAppSendTestDone');
          failed = false;
        case 'already_running':
          text = trKey('uiAppSendTestBusy');
        default:
          text = trKey('uiAppSendTestFailed', {
            'reason': '${result['reason'] ?? result['status']}',
          });
      }
    } on ApiException catch (error) {
      text = error.statusCode == 503 && error.message.contains('寄信服務')
          ? trKey('uiAppSendTestFailed', {
              'reason': trKey('uiAppSendTestNoMail'),
            })
          : planUncertain(error)
          ? trKey('uiAppSendTestUnsure')
          : trKey('uiAppSendTestFailed', {'reason': error.message});
    } catch (_) {
      text = trKey('uiAppSendTestUnsure');
    }
    if (!mounted) return;
    setState(() => _sending = null);
    _say(text, failed: failed);
    await _source.load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _source,
    builder: (context, _) {
      final book = _source.data;
      return ApScaffold(
        title: trKey('uiReportsSchedule'),
        actions: [
          if (book != null && book.schedules.isNotEmpty)
            ApIconButton(
              icon: ApIcons.plus,
              label: trKey('uiAppSendAdd'),
              onPressed: () => unawaited(_open(book)),
            ),
        ],
        body: PlanBody<ScheduleBook>(
          source: _source,
          storage: 'report-schedules',
          builder: _content,
        ),
      );
    },
  );

  List<Widget> _content(BuildContext context, ScheduleBook book, bool wide) {
    final cards = [
      for (final item in book.schedules)
        _ScheduleCard(
          key: ValueKey('schedule-${item.id}'),
          item: item,
          ledger: book.ledger(item.ledgerId)?.displayName ?? '',
          enabled: _switching[item.id] ?? item.enabled,
          switching: _switching.containsKey(item.id),
          sending: _sending == item.id,
          onToggle: (on) => unawaited(_toggle(item, on)),
          onEdit: () => unawaited(_open(book, existing: item)),
          // 停用中的不會寄。
          onTest: book.canTest && item.enabled
              ? () => unawaited(_test(book, item))
              : null,
        ),
    ];
    final list = cards.isEmpty ? [_start(book)] : cards;
    // 手機先說寄給誰、誰看得到，再列出每一個寄送。
    if (!wide) {
      return [_About(book, who: true), ...list, _About(book, how: true)];
    }
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: PlanColumn(list)),
          const SizedBox(width: 16),
          Expanded(flex: 2, child: _About(book, who: true, how: true)),
        ],
      ),
    ];
  }

  /// 還沒有任何寄送：直接選多久一次。
  Widget _start(ScheduleBook book) => ApCard.rows(
    header: Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(trKey('uiAppSendEmpty'), style: ApType.section),
          ),
          Text(
            trKey('uiAppSendEmptyBody'),
            style: ApType.body.copyWith(color: context.ap.text2),
          ),
        ],
      ),
    ),
    dividerInset: 16,
    rows: [
      for (final (freq, name) in [
        ('monthly', trKey('featuresRecurringFrequencyLabelsMonthly')),
        ('weekly', trKey('featuresRecurringFrequencyLabelsWeekly')),
        ('daily', trKey('featuresRecurringFrequencyLabelsDaily')),
      ])
        ApRow(
          title: name,
          subtitle: sendWhat(freq),
          chevron: true,
          onTap: () => unawaited(_open(book, freq: freq)),
        ),
    ],
  );
}

/// 一個寄送：什麼時候、寄哪一本帳的什麼內容、上次的結果、開關。
class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({
    super.key,
    required this.item,
    required this.ledger,
    required this.enabled,
    required this.switching,
    required this.sending,
    required this.onToggle,
    required this.onEdit,
    required this.onTest,
  });

  final ReportSchedule item;
  final String ledger;
  final bool enabled, switching, sending;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;
  final VoidCallback? onTest;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final when = sendWhen(item);
    final problem = sendProblem(item);
    final quiet = ApType.body.copyWith(color: p.text2);
    return ApCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    when,
                    style: ApType.section.copyWith(
                      color: enabled ? null : p.text2,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ApSwitch(
                label: '$when，${trKey('uiAppSendOn')}',
                value: enabled,
                onChanged: switching ? null : onToggle,
              ),
            ],
          ),
          if (ledger.isNotEmpty) Text(ledger, style: ApType.row),
          Text(sendWhat(item.freq), style: quiet),
          const SizedBox(height: 4),
          if (problem != null)
            PlanNotice(trKey('uiAppSendFailed', {'reason': problem}))
          else
            Text(sendLast(item), style: quiet),
          const SizedBox(height: 4),
          Transform.translate(
            // 文字按鈕左邊有 12 的內距，往左移才和上面的字對齊。
            offset: const Offset(-12, 0),
            child: Wrap(
              children: [
                ApButton.text(
                  label: trKey('uiAppSendChange'),
                  onPressed: onEdit,
                ),
                if (onTest != null)
                  ApButton.text(
                    label: trKey('uiAppSendTest'),
                    busy: sending,
                    onPressed: onTest,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 寄給誰、誰看得到、什麼時候真的會寄。
class _About extends StatelessWidget {
  const _About(this.book, {this.who = false, this.how = false});

  final ScheduleBook book;
  final bool who, how;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final email = book.user?.email ?? '';
    Widget line(IconData icon, String text, {bool strong = false}) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 20, color: p.text2),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: strong ? ApType.row : ApType.body.copyWith(color: p.text2),
          ),
        ),
      ],
    );
    return ApCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (who) ...[
            line(
              ApIcons.mail,
              email.isEmpty
                  ? trKey('uiAppSendToYou')
                  : trKey('uiAppSendTo', {'email': email}),
              strong: true,
            ),
            line(ApIcons.eye, trKey('uiAppSendPrivate')),
          ],
          if (how) ...[
            line(ApIcons.clock, trKey('uiAppSendWhen')),
            if (book.user != null && !book.canTest)
              line(ApIcons.info, trKey('uiAppSendTestAdmin')),
          ],
        ],
      ),
    );
  }
}
