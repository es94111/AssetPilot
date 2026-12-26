import '../../api/reconciliation_api.dart';
import '../plan/plan_source.dart';
import '../transactions/tx_refs.dart';
import 'gap.dart';
import 'reconcile_progress.dart';
import 'statement.dart';
import 'statement_guess.dart';

/// 帳戶與分類。
class RefsSource extends PlanSource<TxRefs> {
  @override
  Future<TxRefs> fetch() => TxRefs.load();
}

/// 存好的檔案格式。
class FormatsSource extends PlanSource<List<SavedFormat>> {
  @override
  Future<List<SavedFormat>> fetch() async => [
    for (final row in await api.reconcileFormats())
      (
        id: '${row['id']}',
        name: '${row['name']}',
        format: row['profile'] is Map
            ? StatementFormat.fromJson(
                (row['profile'] as Map).cast<String, dynamic>(),
              )
            : null,
        updatedAt: row['updatedAt'] is num ? row['updatedAt'] as num : 0,
      ),
  ];
}

/// 歷次對帳，最近 20 次。
class HistorySource extends PlanSource<List<ReconcileSession>> {
  /// 在這台手機標示對完的。
  Set<String> finished = const {};

  @override
  Future<List<ReconcileSession>> fetch() async {
    final rows = await api.reconcileSessions();
    finished = await ReconcileProgressStore.finished(api.requestLedgerId);
    return [for (final row in rows) ReconcileSession.fromJson(row)];
  }

  /// 看完結果回來，重看哪幾次對完了。
  Future<void> recount() async {
    finished = await ReconcileProgressStore.finished(api.requestLedgerId);
    changed();
  }
}

typedef ReconcileResult = ({ReconcileSession session, List<DiffItem> items});

/// 一次對帳的結果。
class ResultSource extends PlanSource<ReconcileResult> {
  ResultSource(this.id);

  final String id;

  @override
  Future<ReconcileResult> fetch() async {
    final reply = await api.reconcileSession(id);
    return (
      session: ReconcileSession.fromJson(
        (reply['session'] as Map).cast<String, dynamic>(),
      ),
      items: inOrder([
        for (final item in reply['items'] as List)
          DiffItem.fromJson((item as Map).cast<String, dynamic>()),
      ]),
    );
  }
}
