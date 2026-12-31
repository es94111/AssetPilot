import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../models.dart';
import '../ui/ui.dart';
import 'transaction_form_screen.dart';
import 'transactions/tx_actions.dart';
import 'transactions/tx_detail_body.dart';
import 'transactions/tx_filter.dart';
import 'transactions/tx_refs.dart';

/// 交易明細的整頁。平板的右半邊直接用 [TxDetailView]。
///
/// 只需要 [transaction]；帳戶與分類的名稱沒給時會自己讀。[onChanged] 在這筆被
/// 修改或刪除之後呼叫。
class TransactionDetailScreen extends StatelessWidget {
  const TransactionDetailScreen({
    super.key,
    required this.transaction,
    this.categoryName = '',
    this.accountName = '',
    this.transferAccountName = '',
    this.refs,
    this.linkedOf,
    this.onChanged,
  });

  final Txn transaction;

  /// 名稱讀到之前先顯示的文字。
  final String categoryName;
  final String accountName;
  final String transferAccountName;

  final TxRefs? refs;
  final Txn? Function(Txn tx)? linkedOf;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => TxDetailView(
    transaction: transaction,
    refs: refs,
    names: TxRefs(
      accounts: [
        for (final (id, name) in [
          (transaction.accountId, accountName),
          (transaction.toAccountId, transferAccountName),
        ])
          if (id.isNotEmpty && name.isNotEmpty)
            Account.fromJson({'id': id, 'name': name}),
      ],
      categories: [
        if (categoryName.isNotEmpty)
          Category.fromJson({
            'id': transaction.categoryId,
            'name': categoryName.split(' › ').last,
            'type': transaction.type,
          }),
      ],
    ),
    linkedOf: linkedOf,
    onChanged: onChanged,
  );
}

class TxDetailView extends StatefulWidget {
  const TxDetailView({
    super.key,
    required this.transaction,
    this.refs,
    this.names,
    this.linkedOf,
    this.onChanged,
    this.onClose,
  });

  final Txn transaction;

  /// 清單已經讀好的對照。給了就代表 [transaction] 也來自清單，發票與 AI 標示都是完整的。
  final TxRefs? refs;
  final TxRefs? names;
  final Txn? Function(Txn tx)? linkedOf;
  final VoidCallback? onChanged;

  /// 有給時是平板右半邊，關閉不是返回上一頁。
  final VoidCallback? onClose;

  @override
  State<TxDetailView> createState() => _TxDetailViewState();
}

class _TxDetailViewState extends State<TxDetailView> {
  late Txn _tx = widget.transaction;
  late TxRefs _refs = widget.refs ?? widget.names ?? TxRefs.empty;
  Txn? _linked;
  List<String> _photos = const [];

  /// 清單帶來的內容先顯示；讀最新的內容失敗時才提醒。
  bool _failed = false;
  bool _gone = false;
  int _request = 0;

  bool get _pane => widget.onClose != null;
  bool get _canWrite => !ApiClient.instance.activeLedgerReadOnly && !_gone;

  @override
  void initState() {
    super.initState();
    _linked = _tx.isTransfer ? null : widget.linkedOf?.call(_tx);
    unawaited(_load());
    if (widget.refs == null) unawaited(_loadRefs());
  }

  @override
  void didUpdateWidget(TxDetailView old) {
    super.didUpdateWidget(old);
    if (widget.refs case final refs?) _refs = refs;
    if (widget.transaction.updatedAt != old.transaction.updatedAt &&
        widget.transaction.updatedAt != _tx.updatedAt) {
      unawaited(_load());
    }
  }

  Future<void> _loadRefs() async {
    try {
      final refs = await TxRefs.load();
      if (mounted) setState(() => _refs = refs);
    } catch (_) {
      // 名稱先用上一頁帶來的。
    }
  }

  /// 讀最新的內容，回傳有沒有讀到。[relink] 連綁定的發票一起重讀。
  Future<bool> _load({bool relink = false}) async {
    final request = ++_request;
    try {
      final base = relink || (widget.refs == null && !_tx.invoiceKnown)
          ? await _fromList() ?? _tx
          : _tx;
      final json = await ApiClient.instance.transactionDetail(_tx.id);
      final next = base.withDetail(json);
      final linked = next.isTransfer || next.linkedId.isEmpty
          ? null
          : await txFetch(next.linkedId) ?? _linked;
      if (!mounted || request != _request) return true;
      setState(() {
        _tx = next;
        _linked = linked;
        _photos = [
          if (json['attachments'] case final List<dynamic> photos)
            for (final photo in photos)
              if (photo is Map) '${photo['id']}',
        ];
        _failed = false;
      });
      return true;
    } on ApiException catch (error) {
      if (mounted && request == _request) {
        setState(() {
          _gone = error.statusCode == 404;
          _failed = !_gone;
        });
      }
    } catch (_) {
      if (mounted && request == _request) setState(() => _failed = true);
    }
    return false;
  }

  /// 單筆的 API 沒有回答綁了哪張發票、是不是 AI 建立的，從當天的清單找。
  Future<Txn?> _fromList() async {
    final date = _tx.date;
    final result = await ApiClient.instance.transactions(
      dateFrom: date,
      dateTo: date,
      pageSize: 500,
      includeLinkedInvoice: true,
    );
    return [
      for (final item in result.items)
        Txn.fromJson((item as Map).cast<String, dynamic>()),
    ].where((item) => item.id == _tx.id).firstOrNull;
  }

  void _notify() => widget.onChanged?.call();

  Future<void> _after(Future<TxOutcome> action) async {
    final outcome = await action;
    if (outcome == TxOutcome.none) return;
    if (mounted) await _load();
    _notify();
  }

  void _close() {
    if (!mounted) return;
    _pane ? widget.onClose!() : apClose(context);
  }

  bool _opening = false;

  Future<void> _edit() async {
    if (_opening) return;
    var tx = _tx;
    // 手續費記在另一筆。表單要拿到它的金額，存檔時才會原樣送回；沒帶的話，
    // 伺服器會用卡片的費率重算，把自己填過的改掉。
    if (!tx.isTransfer && !tx.isFxFee && tx.linkedId.isNotEmpty) {
      _opening = true;
      final fee = _linked ?? await txFetch(tx.linkedId);
      _opening = false;
      if (!mounted) return;
      if (fee == null) {
        apToast(context, trKey('uiAppTxFeeUnread'), kind: ApToastKind.error);
        return;
      }
      if (fee.isFxFee) tx = tx.withFxFee(fee.amount);
    }
    final changed = await Navigator.of(context, rootNavigator: true).push<bool>(
      ApPageRoute(
        fullscreenDialog: true,
        builder: (_) => TransactionFormScreen(existing: tx),
      ),
    );
    if (changed != true) return;
    if (mounted) await _load();
    _notify();
  }

  Future<void> _again() async {
    final changed = await Navigator.of(context, rootNavigator: true).push<bool>(
      ApPageRoute(
        fullscreenDialog: true,
        builder: (_) => TransactionFormScreen(copyOf: _tx),
      ),
    );
    if (changed == true) _notify();
  }

  Future<void> _delete() async {
    final outcome = await txDelete(
      context,
      [_tx],
      _refs,
      linkedOf: (_) => _linked,
    );
    await _removed(Future.value(outcome));
  }

  Future<void> _removed(Future<TxOutcome> action) async {
    final outcome = await action;
    if (outcome == TxOutcome.none) return;
    if (outcome == TxOutcome.changed) {
      _close();
    } else if (mounted) {
      await _load();
    }
    _notify();
  }

  void _openLinked() {
    final linked = _linked;
    if (linked == null) return;
    Navigator.of(context, rootNavigator: true).push<void>(
      ApPageRoute(
        builder: (_) => TransactionDetailScreen(
          transaction: linked,
          refs: _refs.accounts.isEmpty ? null : _refs,
          onChanged: () {
            if (mounted) unawaited(_load());
            widget.onChanged?.call();
          },
        ),
      ),
    );
  }

  Widget _body(BuildContext context, double bottom) => TxDetailBody(
    tx: _tx,
    refs: _refs,
    linked: _linked,
    photos: _photos,
    today: txToday(),
    canWrite: _canWrite,
    failed: _failed,
    gone: _gone,
    pane: _pane,
    bottomPadding: bottom,
    onRetry: _load,
    onEdit: _edit,
    onCategory: () => _after(txChangeCategory(context, [_tx], _refs)),
    onTags: () => _after(txChangeTags(context, [_tx])),
    onOpenLinked: _openLinked,
    onPhotosChanged: () async {
      await _load();
      _notify();
    },
    onInvoiceUnbound: () => _load(relink: true),
    onInvoiceChanged: _notify,
    onRestored: _removed,
    onNoteRestored: _after,
  );

  Widget? _bar(BuildContext context) => _canWrite
      ? TxDetailBar(
          tx: _tx,
          onEdit: _edit,
          onChangeDate: () => _after(txChangeDate(context, [_tx])),
          onOriginal: _linked == null ? null : _openLinked,
          onAgain: _again,
          onDelete: _delete,
        )
      : null;

  @override
  Widget build(BuildContext context) {
    final bar = _bar(context);
    if (!_pane) {
      return ApScaffold(
        title: trKey('uiAppTxDetail'),
        actions: const [ApHideAmountsButton()],
        body: Builder(
          builder: (context) =>
              _body(context, ApScaffold.bottomPadding(context)),
        ),
        bottom: bar,
      );
    }
    final p = context.ap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    trKey('uiAppTxDetail'),
                    style: ApType.body.copyWith(color: p.text2),
                  ),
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
        Expanded(child: _body(context, 16)),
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
