import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../../offline/offline_draft_core.dart' show isSameLedger;
import '../../ui/ui.dart';
import '../add/plain_error.dart';
import '../plan/plan_dates.dart' show parseDay;
import '../plan/plan_save.dart' show PlanUnsure;
import '../plan/plan_widgets.dart' show PlanPick, planMoney;
import '../plan/plan_words.dart' show planDay;
import '../settings/edit_sheet.dart' show openSheet;
import '../settings/settings_notice.dart';
import '../transactions/tx_category_picker.dart';
import 'gap.dart';
import 'missing_saver.dart';
import 'reconcile_sources.dart';

/// 銀行有、帳上沒有的一筆，照明細補記。[accountId] 是這次對帳的帳戶。
Future<void> showAddMissing(
  BuildContext context, {
  required DiffItem item,
  required String ledgerId,
  required String accountId,
  required RefsSource refs,
  required VoidCallback onAdded,
  required VoidCallback onUndone,
  required VoidCallback onClosed,
}) async {
  await openSheet<void>(
    context,
    keep: false,
    (_) => _AddMissing(
      page: Navigator.of(context, rootNavigator: true).context,
      item: item,
      ledgerId: ledgerId,
      accountId: accountId,
      refs: refs,
      onAdded: onAdded,
      onUndone: onUndone,
    ),
  );
  onClosed();
}

class _AddMissing extends StatefulWidget {
  const _AddMissing({
    required this.page,
    required this.item,
    required this.ledgerId,
    required this.accountId,
    required this.refs,
    required this.onAdded,
    required this.onUndone,
  });

  /// 面板關掉、甚至離開結果頁以後，提示還是說得出來。
  final BuildContext page;
  final DiffItem item;
  final String ledgerId, accountId;
  final RefsSource refs;
  final VoidCallback onAdded, onUndone;

  @override
  State<_AddMissing> createState() => _AddMissingState();
}

class _AddMissingState extends State<_AddMissing> {
  static const _noteLength = 200;

  late final _saver = MissingSaver.of(widget.ledgerId, widget.item);
  late String _date = widget.item.date;
  late final _note = TextEditingController(
    text: widget.item.statementText.characters.take(_noteLength).toString(),
  );
  String _categoryId = '';
  late String _accountId = widget.accountId;

  /// 使用者改過任何一格，就不再自動帶入分類。
  bool _touched = false;
  bool _busy = false;

  /// 帳戶還沒讀到就按了存。
  bool _asked = false;
  String? _error;

  DiffItem get _item => widget.item;
  String get _type => _item.income ? 'income' : 'expense';

  @override
  void initState() {
    super.initState();
    if (_saver.last case final last?) {
      // 上次沒收到回應：接著用那次的內容，不用重打。
      _date = '${last['date']}';
      _note.text = '${last['note']}';
      _categoryId = '${last['categoryId'] ?? ''}';
      _accountId = '${last['accountId'] ?? ''}';
      _error = trKey('uiReconcileAddUnsure');
    } else {
      unawaited(_guessCategory());
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// 同樣的說明以前記過，分類就先照那樣填。
  Future<void> _guessCategory() async {
    final shop = _item.statementText;
    if (shop.length < 2) return;
    try {
      final api = ApiClient.instance;
      final found = await api.inLedger(
        widget.ledgerId,
        () => api.transactions(type: _type, keyword: shop, pageSize: 20),
      );
      final last = found.items
          .map((row) => Txn.fromJson((row as Map).cast<String, dynamic>()))
          .where((tx) => tx.note.contains(shop) && tx.categoryId.isNotEmpty)
          .firstOrNull;
      if (last == null || !mounted || _touched || _busy) return;
      setState(() => _categoryId = last.categoryId);
    } catch (_) {
      // 只是幫忙先填，查不到就自己選。
    }
  }

  void _set(VoidCallback change) => setState(() {
    _touched = true;
    change();
  });

  /// 停用的信用卡和外幣帳戶不能用。
  List<Account> get _accounts => [
    for (final one in widget.refs.data?.accounts ?? const <Account>[])
      if (one.currency.toUpperCase() == 'TWD' &&
          (one.category != 'credit_card' || one.isActive))
        one,
  ];

  /// 不能用的帳戶不能默默選著。
  String get _account =>
      _accounts.any((one) => one.id == _accountId) ? _accountId : '';

  Future<void> _pickDate() async {
    final picked = await apPickDate(
      context,
      initial: parseDay(_date) ?? LedgerClock.today(),
      today: LedgerClock.today(),
    );
    if (picked != null && mounted) {
      _set(() => _date = LedgerDate.ymd(picked));
    }
  }

  Future<void> _pickCategory() async {
    final picked = await txPickCategory(
      context,
      refs: widget.refs.data!,
      kinds: [_type],
      value: _categoryId,
      parents: true,
      extras: [('', trKey('uiReconcileAddNoCategory'))],
    );
    if (picked != null && mounted) _set(() => _categoryId = picked.id);
  }

  Future<void> _pickAccount() async {
    final picked = await apPickOption<String>(
      context,
      title: trKey('uiReconcileAddAccount'),
      options: [
        ApOption('', trKey('uiReconcileAddNoAccount')),
        for (final one in _accounts) ApOption(one.id, one.name),
      ],
      value: _account,
    );
    if (picked != null && mounted) _set(() => _accountId = picked.value);
  }

  Future<void> _save() async {
    if (_busy) return;
    final api = ApiClient.instance;
    if (!isSameLedger(api.activeLedgerId, widget.ledgerId)) {
      return setState(() => _error = trKey('uiReconcileAddOtherLedger'));
    }
    if (widget.refs.data == null) {
      setState(() => _asked = true);
      if (widget.refs.error != null) unawaited(widget.refs.load());
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final note = _note.text.trim();
    try {
      final added = await _saver.save({
        'date': _date,
        'type': _type,
        'amount': _item.statementAmount,
        'categoryId': _categoryId.isEmpty ? null : _categoryId,
        'accountId': _account.isEmpty ? null : _account,
        'note': note,
        'excludeFromStats': false,
        'tagIds': const <String>[],
        'currency': 'TWD',
      });
      widget.onAdded();
      _tell(added, note);
      if (mounted) apClose(context);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error is PlanUnsure
            ? trKey('uiReconcileAddUnsure')
            : plainError(error);
      });
    }
  }

  void _tell(AddedMissing added, String note) {
    final _AddMissing(:page, :ledgerId, :onUndone) = widget;
    if (!page.mounted) return;
    if (added.existed) {
      return apToast(
        page,
        trKey('uiAppReconcileAddExists'),
        kind: ApToastKind.plain,
      );
    }
    apToast(
      page,
      trKey('uiReconcileAddDone', {
        'name': note.isEmpty ? trKey('uiReconcileItemNoText') : note,
        'amount': planMoney(_item.statementAmount),
      }),
      onAction: () async {
        final gone = await MissingSaver.undo(ledgerId, added.id);
        if (gone) onUndone();
        if (!page.mounted) return;
        apToast(
          page,
          trKey(gone ? 'uiReconcileAddUndone' : 'uiAddUndoFailed'),
          kind: gone ? ApToastKind.success : ApToastKind.error,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.refs,
    builder: (context, _) => PopScope(
      canPop: !_busy,
      child: ApSheet(
        title: trKey(
          _item.income ? 'uiReconcileAddIncome' : 'uiReconcileAddExpense',
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              Text(
                trKey('uiReconcileAddHint'),
                style: ApType.body.copyWith(color: context.ap.text2),
              ),
              ApMoney.flow(
                _item.statementAmount,
                _item.income ? ApFlow.income : ApFlow.expense,
                style: ApType.amountLarge,
                fit: true,
              ),
              AbsorbPointer(absorbing: _busy, child: _fields()),
              if (_error case final error?)
                SettingNotice(error, kind: NoticeKind.bad, live: true),
              ApButton(
                label: trKey('uiReconcileAddSave'),
                large: true,
                busy: _busy,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _fields() {
    final refs = widget.refs, data = refs.data;
    // 還沒讀到時不能寫「先不選」，看起來會像已經決定了。
    final unread = trKey(
      refs.error != null ? 'uiInvestFormUnread' : 'commonLoading',
    );
    final account = _account;
    final category = data?.categoryPath(_categoryId) ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        PlanPick(
          label: trKey('uiReconcileAddDate'),
          value: planDay(parseDay(_date)!, LedgerClock.today()),
          icon: ApIcons.calendar,
          onTap: _pickDate,
        ),
        ApField(
          label: trKey('uiReconcileAddNote'),
          controller: _note,
          maxLines: null,
          textInputAction: TextInputAction.done,
          inputFormatters: [
            FilteringTextInputFormatter.singleLineFormatter,
            LengthLimitingTextInputFormatter(_noteLength),
          ],
          onChanged: (_) => _touched = true,
        ),
        PlanPick(
          label: trKey('uiReconcileAddCategory'),
          value: data == null
              ? unread
              : category.isEmpty
              ? trKey('uiReconcileAddNoCategory')
              : category,
          onTap: data == null ? null : _pickCategory,
        ),
        PlanPick(
          label: trKey('uiReconcileAddAccount'),
          value: data == null
              ? unread
              : account.isEmpty
              ? trKey('uiReconcileAddNoAccount')
              : data.accountName(account),
          helper: data != null && account.isEmpty
              ? trKey('uiReconcileAddAccountHint')
              : null,
          onTap: data == null ? null : _pickAccount,
        ),
        if (data == null && refs.error != null)
          UnreadNotice(trKey('uiAddLoadFailed'), onRetry: refs.load)
        else if (data == null && _asked)
          SettingNotice(
            trKey('uiAddStillLoading'),
            kind: NoticeKind.info,
            live: true,
          ),
      ],
    );
  }
}
