import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import '../ledger_title.dart';
import '../settings/settings_notice.dart';
import '../settings/settings_parts.dart' show SettingsBody;
import '../transactions/ledger_bound.dart';
import 'history_card.dart';
import 'import_card.dart';
import 'reconcile_sources.dart';
import 'result_screen.dart';
import 'statement_import.dart';

/// 對帳：匯入銀行明細，找出帳上和銀行差在哪裡。
///
/// [accountId] 是從帳戶頁打開時先選好的帳戶，換到別本帳就不用。
class ReconciliationScreen extends StatelessWidget {
  const ReconciliationScreen({super.key, this.accountId});

  final String? accountId;

  @override
  Widget build(BuildContext context) => LedgerBound(
    builder: (context, switched) =>
        _Reconciliation(accountId: switched ? '' : accountId ?? ''),
  );
}

class _Reconciliation extends StatefulWidget {
  const _Reconciliation({required this.accountId});

  final String accountId;

  @override
  State<_Reconciliation> createState() => _ReconciliationState();
}

class _ReconciliationState extends State<_Reconciliation> {
  final _refs = RefsSource(), _formats = FormatsSource();
  final _history = HistorySource();
  late final _draft = StatementImport(
    refs: _refs,
    formats: _formats,
    history: _history,
    accountId: widget.accountId,
  );
  late final _changes = Listenable.merge([
    _draft,
    _formats,
    _history,
    LedgerClock.day,
    ApiClient.instance.activeLedgerReadOnlyChanges,
  ]);

  @override
  void initState() {
    super.initState();
    _history.start();
    if (ApiClient.instance.activeLedgerReadOnly) return;
    _refs.start();
    _formats.start();
  }

  @override
  void dispose() {
    _draft.dispose();
    _refs.dispose();
    _formats.dispose();
    _history.dispose();
    super.dispose();
  }

  Future<void> _open(String id) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => ReconcileResultScreen(id: id)),
    );
    if (mounted) await _history.recount();
  }

  void _compared(String id) {
    // 上面蓋著別的頁面時不打斷，結果會在歷次對帳裡。
    if (ModalRoute.of(context)?.isCurrent ?? true) unawaited(_open(id));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _changes,
    builder: (context, _) {
      final canWrite = !ApiClient.instance.activeLedgerReadOnly;
      if (canWrite) {
        _refs.start();
        _formats.start();
      }
      final today = LedgerDate.ymd(LedgerClock.day.value);
      return ApScaffold(
        titleWidget: LedgerPageTitle(trKey('uiAppMoreReconcile')),
        actions: const [ApHideAmountsButton()],
        body: SettingsBody(
          flex: const (3, 2),
          onRefresh: () => Future.wait([
            _history.load(),
            if (canWrite) ...[_refs.load(), _formats.load()],
          ]),
          first: [
            if (canWrite)
              ImportCard(draft: _draft, today: today, onDone: _compared)
            else
              SettingNotice(
                '${trKey('uiReconcileViewerTitle')}\n'
                '${trKey('uiReconcileViewerHint')}',
                kind: NoticeKind.info,
              ),
          ],
          second: [
            HistoryCard(
              source: _history,
              today: today,
              canWrite: canWrite,
              onOpen: _open,
            ),
          ],
        ),
      );
    },
  );
}
