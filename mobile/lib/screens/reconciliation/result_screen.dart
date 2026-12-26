import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../ledger_title.dart';
import '../plan/plan_widgets.dart' show PlanFailed, PlanStale;
import '../settings/settings_parts.dart' show SettingsBody;
import '../transaction_detail_screen.dart';
import '../transactions/ledger_bound.dart';
import 'add_missing.dart';
import 'diff_group.dart';
import 'gap.dart';
import 'reconcile_parts.dart';
import 'reconcile_progress.dart';
import 'reconcile_sources.dart';
import 'result_head.dart';

/// 一次對帳的結果：先說差多少，再列出差在哪幾筆，處理完就完成。
class ReconcileResultScreen extends StatelessWidget {
  const ReconcileResultScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context) =>
      LedgerBound(builder: (context, _) => _Result(id: id));
}

class _Result extends StatefulWidget {
  const _Result({required this.id});

  final String id;

  @override
  State<_Result> createState() => _ResultState();
}

class _ResultState extends State<_Result> {
  final _api = ApiClient.instance;
  final _ledgerId = ApiClient.instance.activeLedgerId;
  late final _source = ResultSource(widget.id);
  final _refs = RefsSource();

  /// 處理到哪裡。還沒從手機讀出來時是 null。
  ReconcileProgress? _progress;
  bool _showMatched = false, _showOutside = false;

  /// 正在打開哪一筆交易。
  String _opening = '';

  @override
  void initState() {
    super.initState();
    _source
      ..addListener(_checkVisited)
      ..start();
    _refs.start();
    ReconcileProgressStore.saves.addListener(_restore);
    unawaited(_restore());
  }

  @override
  void dispose() {
    ReconcileProgressStore.saves.removeListener(_restore);
    _source.dispose();
    _refs.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    final saved = await ReconcileProgressStore.read(_ledgerId, widget.id);
    if (!mounted) return;
    setState(() => _progress = saved);
    _checkVisited();
  }

  /// 畫面關掉以後也要記，例如在別頁按了「復原」。
  void _change(ReconcileProgress Function(ReconcileProgress before) change) {
    unawaited(ReconcileProgressStore.update(_ledgerId, widget.id, change));
    if (mounted && _progress != null) {
      setState(() => _progress = change(_progress!));
    }
  }

  void _mark(DiffItem item, DiffMark? mark, [Booked? booked]) =>
      _change((before) => before.mark(item.id, mark, booked));

  /// 看不出幣別時選的那一種，下一筆沿用。
  String _currency = '';

  /// 帳上現在的樣子，已經刪掉時是 null。
  Future<Txn?> _booked(DiffItem item) async {
    try {
      return Txn.fromJson(
        await _api.inLedger(
          _ledgerId,
          () => _api.transactionDetail(item.ledgerId),
        ),
      );
    } on ApiException catch (error) {
      if (error.statusCode == 404) return null;
      rethrow;
    }
  }

  final _checking = <String>{};

  /// 去改過的交易，回來時看一次現在的內容。已經改對或刪掉的，不必再自己標示。
  void _checkVisited() {
    final progress = _progress, data = _source.data;
    if (progress == null || data == null || _api.activeLedgerReadOnly) return;
    for (final item in data.items) {
      if (item.ledgerId.isEmpty ||
          progress.marks.containsKey(item.id) ||
          !progress.visited.contains(item.id) ||
          !_checking.add(item.id)) {
        continue;
      }
      unawaited(_check(item, data.session));
    }
  }

  Future<void> _check(DiffItem item, ReconcileSession session) async {
    try {
      final fixed = isFixed(item, await _booked(item), session);
      if (fixed && mounted && _progress?.marks[item.id] == null) {
        _mark(item, DiffMark.fixed);
      }
    } catch (_) {
      // 看不到現在的內容就先不標示，下次重讀時再看。
    } finally {
      _checking.remove(item.id);
    }
  }

  Future<void> _open(DiffItem item) async {
    if (_opening.isNotEmpty) return;
    setState(() => _opening = item.id);
    Txn? tx;
    String? problem;
    try {
      tx = await _booked(item);
      if (tx == null) problem = trKey('uiAppTxGone');
    } catch (_) {
      problem = trKey('uiAppErrorBody');
    }
    if (!mounted) return;
    setState(() => _opening = '');
    final canWrite = !_api.activeLedgerReadOnly;
    if (canWrite) _change((before) => before.visit(item.id));
    if (tx == null) {
      apToast(context, problem!, kind: ApToastKind.plain);
      return _checkVisited();
    }
    final refs = _refs.data;
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        builder: (_) => TransactionDetailScreen(
          transaction: tx!,
          categoryName: refs?.categoryPath(tx.categoryId) ?? '',
          accountName: refs?.accountName(tx.accountId) ?? '',
          transferAccountName: refs?.accountName(tx.toAccountId) ?? '',
        ),
      ),
    );
    if (mounted) _checkVisited();
  }

  void _add(DiffItem item, ReconcileSession session) => showAddMissing(
    context,
    item: item,
    ledgerId: _ledgerId,
    accountId: session.accountId,
    refs: _refs,
    written: session.currency,
    chosen: _currency,
    onCurrency: (code) => _currency = code,
    onAdded: (booked) => _mark(item, DiffMark.added, booked),
    onUndone: () => _mark(item, null),
    // 不確定有沒有記好時，那一列也要寫出來。
    onClosed: () {
      if (mounted) setState(() {});
    },
  );

  void _finish() {
    _change((before) => before.finish());
    apToast(context, trKey('uiReconcileResultFinishedToast'));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _source,
      _refs,
      LedgerClock.day,
      _api.activeLedgerReadOnlyChanges,
    ]),
    builder: (context, _) {
      final data = _source.data, progress = _progress;
      if (data != null && progress != null) {
        return _page(context, data, progress);
      }
      return ApScaffold(
        titleWidget: LedgerPageTitle(trKey('uiAppReconcileResult')),
        body: SettingsBody(
          onRefresh: _source.load,
          first: [
            if (_source.error case final error? when data == null)
              _gone(error)
                  ? ApEmptyState(title: trKey('uiReconcileResultGone'))
                  : PlanFailed(error: error, onRetry: _source.load)
            else
              ApCard(child: ApSkeleton.rows(count: 6)),
          ],
        ),
      );
    },
  );

  static bool _gone(Object error) =>
      error is ApiException && error.statusCode == 404 && !error.serverOld;

  Widget _page(
    BuildContext context,
    ReconcileResult data,
    ReconcileProgress progress,
  ) {
    final session = data.session, marks = progress.marks;
    final account = _refs.data?.account(session.accountId);
    final canWrite = !_api.activeLedgerReadOnly;
    final today = LedgerDate.ymd(LedgerClock.day.value);
    final (:inside, :outside) = splitByPeriod(
      data.items,
      session.from,
      session.to,
    );
    final summary = summarize(inside, marks, progress.booked);
    final likely = culprit(inside, marks, progress.booked);
    final ready =
        canWrite &&
        !progress.done &&
        summary.total > 0 &&
        summary.handled == summary.total;

    DiffGroup group(
      DiffKind kind,
      List<DiffItem> items, {
      bool plain = false,
    }) => DiffGroup(
      key: ValueKey((kind, plain)),
      kind: kind,
      items: items,
      plain: plain,
      ledgerId: _ledgerId,
      today: today,
      lines: progress.lines,
      marks: marks,
      booked: progress.booked,
      canWrite: canWrite && !plain,
      likely: likely,
      opening: _opening,
      onMark: _mark,
      onAdd: (item) => _add(item, session),
      onOpen: _open,
    );
    List<DiffItem> of(DiffKind kind) => [
      for (final item in inside)
        if (item.kind == kind) item,
    ];
    final mismatch = of(DiffKind.mismatch);

    return ApScaffold(
      titleWidget: LedgerPageTitle(trKey('uiAppReconcileResult')),
      actions: const [ApHideAmountsButton()],
      bottom: ready
          ? Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: ApLayout.form - 32),
                child: SizedBox(
                  width: double.infinity,
                  child: ApButton(
                    label: trKey('uiReconcileResultFinish'),
                    large: true,
                    onPressed: _finish,
                  ),
                ),
              ),
            )
          : null,
      body: ResultBody(
        onRefresh: _source.load,
        head: [
          if (_source.error != null)
            PlanStale(
              error: _source.error,
              at: _source.savedAt,
              onRetry: _source.loading ? null : _source.load,
            ),
          ResultHead(
            session: session,
            accountName: account?.name ?? '',
            foreign: [
              session.currency,
              account?.currency ?? 'TWD',
            ].any((code) => code.toUpperCase() != 'TWD'),
            summary: summary,
            today: today,
            done: progress.done,
            canWrite: canWrite,
          ),
          ApCard(
            padding: EdgeInsets.zero,
            child: ReconcileFold(
              title: trKey('uiReconcileResultMatched', {
                'count': session.matched,
              }),
              open: _showMatched,
              onToggle: () => setState(() => _showMatched = !_showMatched),
              child: MatchedNote(session),
            ),
          ),
          if (mismatch.isNotEmpty) group(DiffKind.mismatch, mismatch),
        ],
        left: summary.total == 0
            ? null
            : group(DiffKind.statementOnly, of(DiffKind.statementOnly)),
        right: summary.total == 0
            ? null
            : group(DiffKind.ledgerOnly, of(DiffKind.ledgerOnly)),
        foot: [
          if (outside.isNotEmpty)
            ApCard(
              padding: EdgeInsets.zero,
              child: ReconcileFold(
                title: trKey('uiReconcileResultOutside', {
                  'count': outside.length,
                }),
                open: _showOutside,
                onToggle: () => setState(() => _showOutside = !_showOutside),
                child: group(DiffKind.ledgerOnly, outside, plain: true),
              ),
            ),
        ],
      ),
    );
  }
}
