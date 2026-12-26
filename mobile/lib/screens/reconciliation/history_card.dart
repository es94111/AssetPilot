import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanFailed, PlanStale;
import '../reports/report_words.dart' show shortDay;
import 'gap.dart';
import 'reconcile_parts.dart';
import 'reconcile_sources.dart';

/// 歷次對帳。每一次都可以重新打開，接著上次處理到的地方。
class HistoryCard extends StatelessWidget {
  const HistoryCard({
    super.key,
    required this.source,
    required this.today,
    required this.canWrite,
    required this.onOpen,
  });

  final HistorySource source;
  final String today;
  final bool canWrite;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final sessions = source.data;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Semantics(
            header: true,
            child: Text(
              trKey('uiReconcileHistoryTitle'),
              style: ApType.section,
            ),
          ),
        ),
        if (sessions != null && source.error != null)
          PlanStale(
            error: source.error,
            at: source.savedAt,
            onRetry: source.loading ? null : source.load,
          ),
        if (sessions == null)
          source.error != null
              ? PlanFailed(error: source.error, onRetry: source.load)
              : ApCard(child: ApSkeleton.rows(count: 3))
        else if (sessions.isEmpty)
          ApCard(
            child: ApEmptyState(
              title: trKey('uiReconcileHistoryEmpty'),
              message: canWrite ? trKey('uiReconcileHistoryEmptyHint') : null,
            ),
          )
        else
          ApCard.rows(
            dividerInset: 16,
            rows: [for (final one in sessions) _row(context, one)],
          ),
      ],
    );
  }

  Widget _row(BuildContext context, ReconcileSession session) {
    final done = source.finished.contains(session.id);
    final calm = done || session.differences == 0;
    return ApRow(
      title: session.filename.isEmpty
          ? trKey('uiReconcileHistoryNoName')
          : session.filename,
      subtitle: [
        trKey('uiReconcileHistoryWhen', {'time': _when(session.createdAt)}),
        if (session.from.isNotEmpty)
          trKey('uiReconcileHistoryPeriod', {
            'range': periodText(session.from, session.to, today),
          }),
      ].join(' · '),
      amount: Text(
        done
            ? trKey('uiReconcileHistoryDone')
            : session.differences == 0
            ? trKey('uiReconcileHistorySame')
            : trKey('uiReconcileHistoryCount', {'count': session.differences}),
        style: ApType.body.copyWith(
          color: calm ? context.ap.text2 : context.ap.text,
          fontWeight: calm ? FontWeight.w500 : FontWeight.w600,
        ),
      ),
      chevron: true,
      onTap: () => onOpen(session.id),
    );
  }

  /// 帳本時區的時間。
  String _when(int milliseconds) {
    final at = LedgerClock.at(
      DateTime.fromMillisecondsSinceEpoch(milliseconds),
    );
    String two(int value) => '$value'.padLeft(2, '0');
    return '${shortDay(LedgerDate.ymd(at), today)} '
        '${two(at.hour)}:${two(at.minute)}';
  }
}
