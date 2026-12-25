import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_changes.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../../offline/connectivity_service.dart';
import '../../ui/ui.dart';
import '../transaction_detail_screen.dart';
import 'account_actions.dart';
import 'account_detail_body.dart';
import 'account_rules.dart';
import 'account_saver.dart';
import 'account_sections.dart';
import 'accounts_store.dart';

/// 帳戶明細。手機是整頁，平板放在右半邊（有給 [onClose]）。
///
/// 餘額跟著 [store]，走勢、最近交易與每期帳單自己讀。
class AccountDetailView extends StatefulWidget {
  const AccountDetailView({
    super.key,
    required this.store,
    required this.account,
    this.onClose,
    this.onOpen,
  });

  final AccountsStore store;
  final Account account;
  final VoidCallback? onClose;

  /// 平板右半邊換成另一個帳戶。手機是 null，疊一頁新的。
  final ValueChanged<Account>? onOpen;

  @override
  State<AccountDetailView> createState() => _AccountDetailViewState();
}

class _AccountDetailViewState extends State<AccountDetailView> {
  static const _recentCount = 5;

  late Account _account = widget.account;
  final _data = AccountSections();
  final _online = ConnectivityService.instance.isOnline;
  int _seen = ledgerChanges.value;
  int _request = 0;
  bool _busy = false;

  bool get _pane => widget.onClose != null;

  /// 帳上已經沒有這個帳戶，例如別的裝置刪掉了，或換到別本帳。
  bool get _gone =>
      widget.store.accounts != null && widget.store.byId(_account.id) == null;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_follow);
    ledgerRevision.addListener(_onRevision);
    LedgerClock.day.addListener(_onDay);
    _online.addListener(_catchUp);
    unawaited(_load());
  }

  @override
  void dispose() {
    widget.store.removeListener(_follow);
    ledgerRevision.removeListener(_onRevision);
    LedgerClock.day.removeListener(_onDay);
    _online.removeListener(_catchUp);
    super.dispose();
  }

  void _follow() {
    if (!mounted) return;
    final closing = _account.statementClosingDay;
    setState(() => _account = widget.store.byId(_account.id) ?? _account);
    // 剛設定或改了結帳日，每期的範圍都不一樣了。
    if (_account.statementClosingDay != closing) unawaited(_load());
  }

  void _onRevision() {
    if (_seen != ledgerChanges.value) unawaited(_load());
  }

  void _onDay() => scheduleMicrotask(() {
    if (mounted) unawaited(_load());
  });

  void _catchUp() {
    if (_online.value && _data.failed) unawaited(_load());
  }

  Future<void> _load() async {
    if (_gone) return;
    final request = ++_request;
    _seen = ledgerChanges.value;
    final (api, id) = (ApiClient.instance, _account.id);
    Future<void> read<T>(
      AccountSection<T> section,
      Future<T> Function() get,
    ) async {
      T? data;
      var failed = false;
      try {
        data = await widget.store.run(get);
      } catch (_) {
        failed = true;
      }
      // 比較慢的舊回應不能蓋掉新的。
      if (!mounted || request != _request) return;
      setState(() => section.finish(data, failed: failed));
    }

    await Future.wait([
      read(
        _data.history,
        () async => AccountHistory.fromJson(await api.accountHistory(id)),
      ),
      read(_data.recent, () async {
        final reply = await api.transactions(
          accountId: id,
          pageSize: _recentCount,
          includeLinkedInvoice: true,
          mergeTransfers: true,
        );
        return [
          for (final row in reply.items.whereType<Map>())
            Txn.fromJson(row.cast<String, dynamic>()),
        ];
      }),
      if (_account.category == 'credit_card' &&
          _account.statementClosingDay != null)
        read(_data.cycles, () async {
          final reply = await api.accountStatementCycles(id);
          return [
            for (final row in (reply['cycles'] as List).whereType<Map>())
              StatementCycle.fromJson(row.cast<String, dynamic>()),
          ];
        }),
    ]);
  }

  Future<void> _refresh() async {
    await Future.wait([widget.store.load(), _load()]);
  }

  void _openTransaction(Txn tx) =>
      Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              TransactionDetailScreen(transaction: tx, refs: widget.store.refs),
        ),
      );

  void _openAccount(Account account) {
    if (widget.onOpen case final open?) return open(account);
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              AccountDetailView(store: widget.store, account: account),
        ),
      ),
    );
  }

  Future<void> _setActive(bool active) async {
    if (_busy) return;
    setState(() => _busy = true);
    final AccountOutcome outcome;
    try {
      outcome = await setAccountActive(widget.store, _account, active);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (outcome is AccountSaved) {
      apToast(
        context,
        trKey(active ? 'uiAppAccEnabled' : 'uiAppAccDisabled', {
          'name': _account.name,
        }),
      );
    } else {
      sayOutcome(context, outcome);
    }
    if (outcome is! AccountRefused) unawaited(widget.store.load());
  }

  Future<void> _delete() async {
    if (_busy) return;
    setState(() => _busy = true);
    final bool deleted;
    try {
      deleted = await deleteAccount(context, widget.store, _account);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!deleted || !mounted) return;
    _pane ? widget.onClose!() : Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: ApiClient.instance.activeLedgerReadOnlyChanges,
    builder: (context, readOnly, _) => ValueListenableBuilder<bool>(
      valueListenable: amountsHidden,
      builder: (context, hidden, _) =>
          _page(context, canWrite: !readOnly && !_gone, hidden: hidden),
    ),
  );

  Widget _page(
    BuildContext context, {
    required bool canWrite,
    required bool hidden,
  }) {
    final bar = canWrite
        ? AccountDetailBar(
            busy: _busy,
            active: _account.isCard ? _account.isActive : null,
            onEdit: () => openAccountForm(context, widget.store, _account),
            onActive: _setActive,
            onDelete: _delete,
          )
        : null;
    Widget body(double bottom) => AccountDetailBody(
      account: _account,
      store: widget.store,
      data: _data,
      canWrite: canWrite && !_busy,
      gone: _gone,
      hidden: hidden,
      bottomPadding: bottom,
      onRefresh: _refresh,
      onRetry: _load,
      onOpen: _openTransaction,
      onAll: () => openAccountTransactions(context, _account.id),
      onEdit: () => openAccountForm(context, widget.store, _account),
      onRepay: canWrite && !_busy && _account.isCard && _account.balance < 0
          ? () => openRepay(context, widget.store, account: _account)
          : null,
      onAccount: _openAccount,
      onRates: () => openRates(context, widget.store),
    );
    if (!_pane) {
      return ApScaffold(
        title: _account.name,
        actions: const [ApHideAmountsButton()],
        body: Builder(
          builder: (context) => body(ApScaffold.bottomPadding(context)),
        ),
        bottom: bar,
      );
    }
    final p = context.ap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(_account.name, style: ApType.section),
                ),
              ),
              ApIconButton(
                icon: ApIcons.x,
                label: trKey('commonClose'),
                onPressed: widget.onClose,
              ),
            ],
          ),
        ),
        Expanded(child: body(16)),
        if (bar != null)
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: p.line)),
            ),
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              MediaQuery.paddingOf(context).bottom + 8,
            ),
            child: bar,
          ),
      ],
    );
  }
}
