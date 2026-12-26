import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../accounts/account_saver.dart' show readFailure;
import '../settings/settings_act.dart' show ActProblem;
import '../settings/settings_notice.dart';
import 'allocation.dart';
import 'candidates.dart';
import 'invoice_frame.dart';
import 'invoice_models.dart';
import 'invoice_slip.dart';
import 'invoice_words.dart';
import 'invoices_store.dart';
import 'linked_to.dart';
import 'record_form.dart';
import 'record_new.dart';

/// 一張發票：看內容，決定是哪一筆支出。手機是整頁，平板放在右半邊（有給 [onClose]）。
class InvoiceView extends StatefulWidget {
  const InvoiceView({
    super.key,
    required this.store,
    required this.id,
    this.onClose,
  });

  final InvoicesStore store;
  final String id;
  final VoidCallback? onClose;

  @override
  State<InvoiceView> createState() => _InvoiceViewState();
}

class _InvoiceViewState extends State<InvoiceView> {
  InvoiceDetail? _invoice;
  Object? _failure;

  /// 已綁定的，正在改綁別筆。
  bool _moving = false;
  RecordForm? _record;
  bool _allocating = false;

  /// 正在存哪一個動作。存的期間其他動作都鎖住，才不會同時送出兩個決定。
  String _busy = '';
  String? _problem;

  /// 第幾次換內容。比較慢的舊回應不能蓋掉剛改好的。
  int _reads = 0;

  InvoicesStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _store.updated.addListener(_follow);
    unawaited(_load());
  }

  @override
  void dispose() {
    _store.updated.removeListener(_follow);
    _record?.dispose();
    super.dispose();
  }

  void _follow() {
    final next = _store.updated.value;
    if (next?.id != widget.id) return;
    _reads++;
    setState(() => _invoice = next);
  }

  Future<void> _load() async {
    final read = ++_reads;
    setState(() => _failure = null);
    try {
      final next = await _store.read(widget.id);
      if (mounted && read == _reads) setState(() => _invoice = next);
    } catch (error) {
      if (mounted && read == _reads) setState(() => _failure = error);
    }
  }

  /// 這一頁可能已經換成下一張，提示要放在還在的畫面上。
  BuildContext get _page => Navigator.of(context, rootNavigator: true).context;

  /// 送出修改，做成了才回傳 true。沒做成的原因寫在畫面上，已經離開就用提示說。
  Future<bool> _change(
    String name,
    Map<String, dynamic> change,
    bool Function(InvoiceDetail now) done,
  ) async {
    if (_busy.isNotEmpty) return false;
    final page = _page;
    setState(() {
      _busy = name;
      _problem = null;
    });
    final result = await _store.change(widget.id, change, done);
    if (mounted) {
      setState(() {
        _busy = '';
        _problem = result.problem;
      });
      if (result.stale) unawaited(_load());
    } else if (result.problem case final problem? when page.mounted) {
      apToast(page, problem, kind: ApToastKind.error);
    }
    return result.problem == null;
  }

  static Future<void> _undo(
    BuildContext page,
    InvoicesStore store,
    String id,
    Map<String, dynamic> change,
    bool Function(InvoiceDetail now) done,
    String said,
  ) async {
    final result = await store.change(id, change, done);
    if (!page.mounted) return;
    final problem = result.problem;
    apToast(
      page,
      problem == null
          ? said
          : problem == trKey('uiInvoicesUnsure')
          ? trKey('uiInvoicesUndoUnsure')
          : problem,
      kind: problem == null ? ApToastKind.success : ApToastKind.error,
    );
  }

  Future<void> _bind(ExpenseRef expense) async {
    final (store, page, id) = (_store, _page, widget.id);
    final (before, shop) = (_invoice!.transactionId, _invoice!.shop);
    final queue = store.todoIds;
    final saved = await _change(expense.id, {
      'transactionId': expense.id,
    }, (now) => now.transactionId == expense.id);
    if (!saved || !page.mounted) return;
    apHaptic(ApHaptic.saved);
    apToast(
      page,
      trKey('uiInvoicesBound', {
        'shop': shop,
        'date': invoiceDay(expense.date),
        'amount': sayAmount(expense.amount),
      }),
      onAction: () => unawaited(
        _undo(
          page,
          store,
          id,
          {'transactionId': before},
          (now) => now.transactionId == before,
          trKey(
            before == null ? 'uiInvoicesUndone' : 'uiInvoicesReboundUndone',
            {'shop': shop},
          ),
        ),
      ),
    );
    if (mounted) setState(() => _moving = false);
    if (before == null) store.decided(id, queue);
  }

  Future<void> _unbind() async {
    final (store, page, id) = (_store, _page, widget.id);
    final (before, shop) = (_invoice!.transactionId, _invoice!.shop);
    final saved = await _change('unbind', {
      'transactionId': null,
    }, (now) => now.transactionId == null);
    if (!saved || !page.mounted) return;
    apToast(
      page,
      trKey('uiInvoicesUnbound', {'shop': shop}),
      onAction: () => unawaited(
        _undo(
          page,
          store,
          id,
          {'transactionId': before},
          (now) => now.transactionId == before,
          trKey('uiInvoicesReboundUndone', {'shop': shop}),
        ),
      ),
    );
    if (mounted) setState(() => _moving = false);
  }

  Future<void> _ignore(bool ignored) async {
    final (store, page, id) = (_store, _page, widget.id);
    final shop = _invoice!.shop;
    final queue = store.todoIds;
    final saved = await _change('ignore', {
      'ignored': ignored,
    }, (now) => now.ignored == ignored);
    if (!saved || !page.mounted) return;
    if (!ignored) {
      // 也會換掉還沒消失的「移到不處理」，那一則的「復原」已經沒有意義。
      apToast(page, trKey('uiInvoicesSkipUndone', {'shop': shop}));
      return;
    }
    apToast(
      page,
      trKey('uiInvoicesSkipDone', {'shop': shop}),
      onAction: () => unawaited(
        _undo(
          page,
          store,
          id,
          {'ignored': false},
          (now) => !now.ignored,
          trKey('uiInvoicesSkipUndone', {'shop': shop}),
        ),
      ),
    );
    store.decided(id, queue);
  }

  void _openRecord() => setState(() {
    _problem = null;
    _record = RecordForm(_store, _invoice!);
  });

  void _closeRecord() {
    final form = _record;
    setState(() => _record = null);
    form?.dispose();
  }

  Future<void> _saveRecord() async {
    FocusManager.instance.primaryFocus?.unfocus();
    // 平板上存到一半可以改看別張，這一頁就不在了。
    final (store, page, id, form) = (_store, _page, widget.id, _record!);
    final queue = store.todoIds;
    final saved = await form.save(page);
    if (saved == null) {
      final problem = form.problem;
      if (!mounted && page.mounted && problem != null) {
        apToast(page, problem, kind: ApToastKind.error);
      }
      return;
    }
    if (mounted) _closeRecord();
    store.decided(id, queue);
  }

  Future<bool> _saveAllocation(
    Map<String, dynamic> change,
    bool Function(InvoiceDetail now) done,
  ) async {
    final page = _page;
    final saved = await _change('allocation', change, done);
    if (saved && page.mounted) apToast(page, trKey('uiInvoicesPaySaved'));
    return saved;
  }

  // ── 畫面 ───────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_store, amountsHidden, _record]),
    builder: (context, _) {
      // 正在記帳時不能離開，才看得到有沒有記好。
      final saving = _record?.saving ?? false;
      final close = widget.onClose;
      return PopScope(
        canPop: !saving && close == null,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && !saving) close?.call();
        },
        child: InvoiceFrame(
          title: _title,
          onClose: close,
          closable: !saving,
          bar: _bar(),
          body: _body,
        ),
      );
    },
  );

  bool get _deciding => switch (_invoice) {
    final invoice? => invoice.pending && invoice.total != 0,
    null => false,
  };

  String get _title =>
      trKey(_deciding ? 'uiInvoicesPanelDecide' : 'uiInvoicesPanelTitle');

  Widget _body(BuildContext context, double bottom) {
    final invoice = _invoice;
    if (invoice == null) {
      final failure = _failure;
      if (failure is ApiException &&
          failure.statusCode == 404 &&
          !failure.serverOld) {
        return ApEmptyState(
          title: trKey('uiInvoicesGone'),
          message: trKey('uiInvoicesGoneHint'),
        );
      }
      if (failure != null) {
        return ApErrorState(
          title: trKey('uiInvoicesLoadFailed'),
          message: readFailure(failure),
          onRetry: _load,
        );
      }
      return const Padding(
        padding: EdgeInsets.all(16),
        child: ApSkeleton(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              ApBone(width: 160, height: 24),
              ApBone(width: 128, height: 40),
              ApBone(height: 160, radius: ApCorner.card),
            ],
          ),
        ),
      );
    }
    return SingleChildScrollView(
      // 和清單並排時，點狀態列只捲清單。
      primary: widget.onClose == null,
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottom),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 20,
        children: [
          _head(context, invoice),
          if (_record case final form?)
            RecordNew(form)
          else
            ..._decide(invoice),
        ],
      ),
    );
  }

  Widget _head(BuildContext context, InvoiceDetail invoice) {
    final p = context.ap;
    final at = _store.todoIds.indexOf(widget.id) + 1;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (at > 0)
            Text(
              trKey('uiInvoicesPosition', {
                'at': at,
                'of': _store.todoIds.length,
              }),
              style: ApType.sub.copyWith(color: p.text2),
            ),
          const SizedBox(height: 4),
          Semantics(
            header: true,
            liveRegion: true,
            child: Text(invoice.shop, style: ApType.section),
          ),
          ApMoney(invoice.total, style: ApType.amountLarge, fit: true),
          Text(
            trKey('uiTxInvoiceIssued', {'date': invoiceDay(invoice.issueDate)}),
            style: ApType.body.copyWith(color: p.text2),
          ),
        ],
      ),
    );
  }

  List<Widget> _decide(InvoiceDetail invoice) {
    final linked = invoice.transactionId != null;
    return [
      if (_deciding || linked && _moving)
        Candidates(
          // 綁到別筆之後，剛才那一筆已經不是候選。
          key: ValueKey(invoice.transactionId),
          store: _store,
          invoice: invoice,
          busy: _busy,
          onBind: _bind,
        )
      else if (linked)
        LinkedTo(
          key: ValueKey(invoice.transactionId),
          store: _store,
          invoice: invoice,
          onBack: _load,
        )
      else if (invoice.covered)
        SettingNotice(
          trKey('uiInvoicesCoveredHint'),
          title: trKey('uiInvoicesCoveredTitle'),
          kind: NoticeKind.info,
        )
      else if (invoice.ignored)
        SettingNotice(
          trKey('uiInvoicesSkipHint'),
          title: trKey('uiInvoicesSkipTitle'),
          kind: NoticeKind.info,
        )
      else
        SettingNotice(
          trKey('uiInvoicesZeroHint'),
          title: trKey('uiInvoicesZeroTitle'),
          kind: NoticeKind.info,
        ),
      if (_problem case final problem?) ProblemNotice(ActProblem(problem)),
      InvoiceSlip(invoice: invoice, refs: _store.refs),
      Allocation(
        // 伺服器上的內容變了才重來，沒存成時填的都留著。
        key: ValueKey(
          [
            invoice.transactionId,
            invoice.paidAmount,
            invoice.allocationMethod,
            invoice.voucherAmount,
            invoice.covered,
            for (final item in invoice.items) ...[
              item.id,
              item.categoryId,
              item.manualAmount,
              item.netAmount,
            ],
          ].join('|'),
        ),
        invoice: invoice,
        refs: _store.refs,
        locked: _busy.isNotEmpty,
        open: _allocating,
        onOpen: (open) => setState(() => _allocating = open),
        onSave: _saveAllocation,
      ),
    ];
  }

  Widget? _bar() {
    final invoice = _invoice;
    if (invoice == null) return null;
    if (_record case final form?) {
      return RecordBar(form: form, onCancel: _closeRecord, onSave: _saveRecord);
    }
    final free = _busy.isEmpty;
    final buttons = [
      if (invoice.transactionId != null) ...[
        ApButton.outline(
          label: trKey(_moving ? 'uiInvoicesMoveCancel' : 'uiInvoicesMoveOpen'),
          onPressed: free ? () => setState(() => _moving = !_moving) : null,
        ),
        ApButton.outline(
          label: trKey('uiTxInvoiceUnbind'),
          busy: _busy == 'unbind',
          onPressed: free ? _unbind : null,
        ),
      ] else if (invoice.ignored)
        ApButton.outline(
          label: trKey('uiInvoicesSkipBack'),
          icon: ApIcons.undo2,
          busy: _busy == 'ignore',
          onPressed: free ? () => _ignore(false) : null,
        )
      else if (!invoice.covered) ...[
        if (_deciding)
          ApButton.outline(
            label: trKey('uiInvoicesRecordOpen'),
            onPressed: free ? _openRecord : null,
          ),
        ApButton.outline(
          label: trKey('uiInvoicesSkipButton'),
          busy: _busy == 'ignore',
          onPressed: free ? () => _ignore(true) : null,
        ),
      ],
    ];
    if (buttons.isEmpty) return null;
    return Row(
      spacing: 8,
      children: [for (final button in buttons) Expanded(child: button)],
    );
  }
}
