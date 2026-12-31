import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../ledger_changes.dart';
import '../ledger_clock.dart';
import '../models.dart';
import '../offline/connectivity_service.dart';
import '../ui/ui.dart';
import 'calendar/calendar_screen.dart';
import 'first_entry_card.dart';
import 'ledger_title.dart';
import 'transaction_detail_screen.dart';
import 'transaction_form_screen.dart';
import 'transactions/tx_actions.dart';
import 'transactions/tx_drafts.dart';
import 'transactions/tx_export_button.dart';
import 'transactions/tx_filter.dart';
import 'transactions/tx_header.dart';
import 'transactions/tx_list.dart';
import 'transactions/tx_refs.dart';
import 'transactions/tx_selection_bar.dart';
import 'transactions/tx_store.dart';
import 'transfer/transfer_screen.dart';

enum CashFlowType { income, expense }

/// 交易清單。寬度夠時左邊是清單、右邊是明細。
///
/// 從首頁的收支、日期或分類點進來時，用 `initial…` 帶入條件。
class TransactionsScreen extends StatefulWidget {
  final ({DateTime month, CashFlowType type})? initialCashFlow;
  final DateTime? initialDateFrom;
  final DateTime? initialDateTo;
  final String? initialCategoryId;

  /// 從帳戶點進來時，看這個帳戶全部日期、全部類型的交易。
  final String? initialAccountId;
  final bool categorySourceReport;

  /// 從報表、行事曆點進來時，直接給整組條件。
  final TxFilter? initialFilter;
  final VoidCallback? onLedgerChanged;

  const TransactionsScreen({
    super.key,
    this.initialCashFlow,
    this.initialDateFrom,
    this.initialDateTo,
    this.initialCategoryId,
    this.initialAccountId,
    this.categorySourceReport = false,
    this.initialFilter,
    this.onLedgerChanged,
  });

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen>
    with WidgetsBindingObserver {
  /// 內容寬度到這裡才分兩欄，明細那一半才放得下。
  static const _splitWidth = 700.0;

  late final _store = TxStore(_initialFilter());
  final _search = TextEditingController();
  final _listKey = GlobalKey<TxListState>();
  bool _searching = false;

  TxRefs? _refs;
  Map<String, String> _tagNames = const {};
  final _selected = <String, Txn>{};

  /// 按了「選取」。長按開始的多選，全部取消就結束，所以不算在這裡。
  bool _picking = false;
  bool get _selecting => _picking || _selected.isNotEmpty;
  Txn? _current;
  bool _split = false;
  bool _busy = false;

  /// 上次重讀時，帳目變過幾次。之後沒有再變就不用重讀第二遍。
  int _seen = ledgerChanges.value;

  /// 畫面上的「今天」。沒有自己選過日期時，換月之後清單跟著換。
  DateTime _today = txToday();
  bool _pickedDates = false;

  /// 畫面可能和帳上不一樣，連得上時要重讀。
  bool _stale = false;
  final _online = ConnectivityService.instance.isOnline;

  bool get _drilldown =>
      widget.initialFilter != null ||
      widget.initialCashFlow != null ||
      widget.initialDateFrom != null ||
      widget.initialDateTo != null ||
      (widget.initialCategoryId ?? '').isNotEmpty ||
      (widget.initialAccountId ?? '').isNotEmpty;

  TxFilter _initialFilter() {
    if (widget.initialFilter case final filter?) return filter;
    if (!_drilldown) return TxFilter.month(txToday());
    if (widget.initialAccountId case final id? when id.isNotEmpty) {
      return TxFilter(accountId: id);
    }
    final flow = widget.initialCashFlow;
    var filter = TxFilter(
      type: flow?.type.name ?? 'expense',
      statsOnly: true,
      categoryId: widget.initialCategoryId ?? '',
      reportShare: widget.categorySourceReport,
    );
    if (flow != null) {
      final month = TxFilter.month(flow.month);
      filter = filter.withDates(month.from, month.to);
    }
    if (widget.initialDateFrom != null || widget.initialDateTo != null) {
      filter = filter.withDates(widget.initialDateFrom, widget.initialDateTo);
    }
    return filter;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _online.addListener(_catchUp);
    ledgerRevision.addListener(_onLedgerRevision);
    LedgerClock.day.addListener(_followToday);
    _store.addListener(_syncCurrent);
    unawaited(_store.load());
    unawaited(_loadRefs());
    // 從標籤頁點進來時，篩選那一顆要寫得出標籤的名稱。
    if (_store.filter.tagIds.isNotEmpty) unawaited(_readTagNames());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _online.removeListener(_catchUp);
    ledgerRevision.removeListener(_onLedgerRevision);
    LedgerClock.day.removeListener(_followToday);
    _search.dispose();
    _store.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (!_followToday()) _catchUp();
  }

  /// 過了一天就更新「今天、昨天」。沒有自己選日期的人，換月時換到新的月份。
  /// 回傳有沒有因此重新讀取。
  bool _followToday() {
    final before = _today;
    _today = txToday();
    if (before == _today) return false;
    final moved =
        !_drilldown &&
        !_pickedDates &&
        (before.year != _today.year || before.month != _today.month);
    if (!moved) {
      // 可能正在建立畫面，下一格再更新。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return false;
    }
    final month = TxFilter.month(_today);
    final next = _store.filter.withDates(month.from, month.to);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _filter(next);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    return true;
  }

  /// 別的地方改了帳。自己剛改完、已經重讀過的不算。
  void _onLedgerRevision() {
    if (_seen != ledgerChanges.value) unawaited(_refresh(quiet: true));
  }

  void _catchUp() {
    if (_stale && _online.value) unawaited(_refresh(quiet: true));
  }

  /// 重新讀取之後，右邊的明細與選取的項目換成最新的內容。
  void _syncCurrent() {
    if (_store.loading || !mounted) return;
    final fresh = {for (final item in _store.items) item.id: item};
    setState(() {
      if (_current case final current?) {
        // 篩選帳戶時打開的是轉入那一筆，拿掉篩選後清單只剩轉出那一筆。
        _current =
            fresh[current.id] ??
            (current.isTransfer ? fresh[current.linkedId] : null) ??
            current;
      }
      for (final id in _selected.keys.toList()) {
        if (fresh[id] case final item?) _selected[id] = item;
      }
    });
  }

  Future<bool> _loadRefs() async {
    try {
      final refs = await TxRefs.load();
      if (mounted) setState(() => _refs = refs);
      return true;
    } catch (_) {
      // 之前讀到的還能用；第一次就失敗時先只顯示備註與金額。
      if (mounted) setState(() => _refs ??= TxRefs.empty);
      return false;
    }
  }

  Future<void> _refresh({bool quiet = false}) async {
    _seen = ledgerChanges.value;
    if (_store.filter.tagIds.isNotEmpty) await _refreshTags();
    if (!mounted) return;
    final (read, _) = await (_store.refresh(), _loadRefs()).wait;
    _stale = !read;
    if (!read && !quiet && mounted && _store.error == null) {
      apToast(context, trKey('uiAppTxRefreshFailed'), kind: ApToastKind.error);
    }
  }

  /// 自己改過資料，馬上更新這一頁。其他地方由 [ledgerRevision] 通知。
  void _changed({bool quiet = false}) {
    if (mounted) unawaited(_refresh(quiet: quiet));
  }

  /// 使用者改了條件。
  void _choose(TxFilter next) {
    final now = _store.filter;
    if (next.from != now.from || next.to != now.to) _pickedDates = true;
    _filter(next);
  }

  void _filter(TxFilter next) {
    if (next.keyword != _search.text.trim()) _search.text = next.keyword;
    if (next.tagIds.isNotEmpty) unawaited(_loadTagNames(next.tagIds));
    setState(_endSelecting);
    if (_listKey.currentContext case final context? when context.mounted) {
      final scroll = PrimaryScrollController.maybeOf(context);
      if (scroll != null && scroll.hasClients) scroll.jumpTo(0);
    }
    unawaited(_store.apply(next));
  }

  Future<void> _loadTagNames(List<String> ids) async {
    if (!ids.every(_tagNames.containsKey)) await _readTagNames();
  }

  Future<bool> _readTagNames() async {
    try {
      final tags = TxnTag.listFrom(await ApiClient.instance.tags());
      if (!mounted) return false;
      setState(() => _tagNames = {for (final tag in tags) tag.id: tag.name});
      return true;
    } catch (_) {
      // 標籤那一顆先寫「標籤」，或沿用上次的名稱。
      return false;
    }
  }

  /// 標籤可能改名了。已經刪掉的要從條件拿掉，不然伺服器不接受，整頁讀不到。
  Future<void> _refreshTags() async {
    if (!await _readTagNames()) return;
    final filter = _store.filter;
    final left = [...filter.tagIds.where(_tagNames.containsKey)];
    if (left.length < filter.tagIds.length) {
      _filter(filter.copyWith(tagIds: left));
    }
  }

  // ── 搜尋 ───────────────────────────────────────────────────

  void _toggleSearch() {
    if (_searching && _store.filter.keyword.isNotEmpty) {
      _search.clear();
      _filter(_store.filter.copyWith(keyword: ''));
    } else if (_searching) {
      _search.clear();
    }
    setState(() => _searching = !_searching);
  }

  // ── 單筆 ───────────────────────────────────────────────────

  void _open(Txn tx) {
    if (_split) {
      setState(() => _current = tx);
      return;
    }
    // 蓋住底部導覽，明細的按鈕才放得下。
    Navigator.of(context, rootNavigator: true).push<void>(
      ApPageRoute(
        builder: (_) => TransactionDetailScreen(
          transaction: tx,
          refs: _refs,
          linkedOf: _store.linkedOf,
          onChanged: _changed,
        ),
      ),
    );
  }

  Future<void> _after(Future<TxOutcome> action) async {
    final outcome = await action;
    if (outcome == TxOutcome.none) return;
    if (mounted) setState(_endSelecting);
    // 剛說過沒收到回應，重讀又失敗時不要再跳一次提示。
    _changed(quiet: outcome == TxOutcome.unsure);
  }

  Future<TxOutcome> _delete(List<Txn> items) async {
    final outcome = await txDelete(
      context,
      items,
      _refs ?? TxRefs.empty,
      linkedOf: _store.linkedOf,
    );
    // 右邊正在看的可能是一起刪掉的另一邊。
    if (_current case final current?
        when outcome == TxOutcome.changed &&
            items.any((item) => txSameGroup(item, current))) {
      _current = null;
    }
    if (outcome == TxOutcome.changed && mounted) {
      setState(_endSelecting);
      await _listKey.currentState?.collapse(items);
    }
    return outcome;
  }

  // ── 多選 ───────────────────────────────────────────────────

  void _endSelecting() {
    _picking = false;
    _selected.clear();
  }

  void _toggle(Txn tx) {
    if (!_selected.containsKey(tx.id) && _selected.length >= txBatchLimit) {
      apToast(
        context,
        trKey('featuresTransactionsBatchLimit', {'count': txBatchLimit}),
        kind: ApToastKind.plain,
      );
      return;
    }
    setState(() {
      if (_selected.remove(tx.id) == null) _selected[tx.id] = tx;
    });
  }

  Future<void> _batch(
    Future<TxOutcome> Function(List<Txn> items) action,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _after(action(_selected.values.toList()));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── 草稿 ───────────────────────────────────────────────────

  Future<void> _openDrafts() async {
    final opened = await txOpenDrafts(
      context,
      onLedgerChanged: widget.onLedgerChanged,
      onPosted: _changed,
    );
    if (opened && mounted) _changed();
  }

  // ── 畫面 ───────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: ApiClient.instance.activeLedgerReadOnlyChanges,
    builder: (context, readOnly, _) => PopScope(
      // 多選中按返回，是離開多選。
      canPop: !_selecting,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(_endSelecting);
      },
      child: Builder(builder: (context) => _page(context, readOnly)),
    ),
  );

  Widget _page(BuildContext context, bool readOnly) {
    final selecting = _selecting;
    final covers = TxNavCover.applies(context);
    final bar = selecting ? _selectionBar() : null;
    return TxNavCover(
      bar: covers ? bar : null,
      child: ApScaffold(
        titleWidget: selecting
            ? LedgerTitle(
                canSwitch: false,
                child: TxSelectionTitle(
                  items: _selected.values.toList(),
                  oneAccount: _store.filter.accountId.isNotEmpty,
                ),
              )
            : TxTitle(readOnly: readOnly),
        actions: selecting
            ? [
                ApIconButton(
                  icon: ApIcons.x,
                  label: trKey('uiAppTxSelectEnd'),
                  onPressed: () => setState(_endSelecting),
                ),
              ]
            : _actions(),
        body: LayoutBuilder(
          builder: (context, box) {
            _split = box.maxWidth >= _splitWidth;
            final list = _list(readOnly);
            if (!_split) return list;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: (box.maxWidth * .5).clamp(360, 480),
                  child: list,
                ),
                VerticalDivider(width: 1, color: context.ap.line),
                Expanded(
                  child: ApSwap(id: _current?.id, child: _pane()),
                ),
              ],
            );
          },
        ),
        bottom: bar == null || covers
            ? null
            : ApCard(padding: const EdgeInsets.all(4), child: bar),
      ),
    );
  }

  List<Widget> _actions() => [
    ApIconButton(
      icon: _searching ? ApIcons.searchX : ApIcons.search,
      label: trKey(_searching ? 'uiAppTxSearchClose' : 'uiAppTxSearch'),
      onPressed: _toggleSearch,
    ),
    const ApHideAmountsButton(),
    TxDraftWatcher(
      builder: (context, count) => ApIconButton(
        icon: ApIcons.inbox,
        label: count.total == 0
            ? trKey('uiAppTxDrafts')
            : trKey('uiAppTxDraftsN', {'count': count.total}),
        badge: count.total,
        onPressed: _openDrafts,
      ),
    ),
  ];

  Widget _selectionBar() => TxSelectionBar(
    busy: _busy || _selected.isEmpty,
    onCategory: () => _batch(
      (items) => txChangeCategory(context, items, _refs ?? TxRefs.empty),
    ),
    onDate: () => _batch((items) => txChangeDate(context, items)),
    onTags: () => _batch((items) => txChangeTags(context, items)),
    onDelete: () => _batch(_delete),
  );

  Widget _list(bool readOnly) => Column(
    children: [
      if (_searching)
        TxSearchBox(
          controller: _search,
          onSearch: (keyword) {
            if (keyword == _store.filter.keyword) return;
            _filter(_store.filter.copyWith(keyword: keyword));
          },
        ),
      Expanded(
        child: TxList(
          key: _listKey,
          store: _store,
          refs: _refs,
          header: [
            ListenableBuilder(
              listenable: _store,
              builder: (context, _) => TxFilterBar(
                filter: _store.filter,
                refs: _refs ?? TxRefs.empty,
                tags: _tagNames,
                onChanged: _choose,
              ),
            ),
            const SizedBox(height: 8),
            if (!_drilldown) TxDraftNotice(onTap: _openDrafts),
            ListenableBuilder(
              listenable: _store,
              builder: (context, _) => TxListBar(
                count: _store.loaded && _store.error == null
                    ? _store.shownTotal
                    : null,
                export: TxExportButton(store: _store, enabled: !_selecting),
                canSelect: !readOnly && _store.items.isNotEmpty,
                onSelect: _selecting
                    ? null
                    : () => setState(() => _picking = true),
                onCalendar: _drilldown ? null : _openCalendar,
              ),
            ),
          ],
          newcomer: _drilldown ? null : _newcomer(readOnly),
          selecting: _selecting,
          onAdd: _add,
          selected: _selected.keys.toSet(),
          current: _split ? _current : null,
          readOnly: readOnly,
          monthly: !_drilldown,
          onRefresh: _refresh,
          onOpen: _open,
          onSelect: _toggle,
          onCategory: (tx) =>
              _after(txChangeCategory(context, [tx], _refs ?? TxRefs.empty)),
          onDelete: (tx) => _after(_delete([tx])),
          onFilter: _choose,
        ),
      ),
    ],
  );

  void _openCalendar() => unawaited(
    Navigator.of(context)
        .push<void>(ApPageRoute(builder: (_) => const CalendarScreen())),
  );

  void _add() => unawaited(
    Navigator.of(context, rootNavigator: true).push<bool>(
      ApPageRoute(
        fullscreenDialog: true,
        builder: (_) => const TransactionFormScreen(),
      ),
    ),
  );

  /// 整本帳還沒有交易：只有一張大卡，和還沒送出的草稿。
  Widget _newcomer(bool readOnly) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TxDraftNotice(onTap: _openDrafts),
        FirstEntryCard(
          title: trKey('uiAppTxEmpty'),
          hint: trKey(
            readOnly ? 'uiHomeWelcomeViewerHint' : 'uiHomeWelcomeHint',
          ),
          onAdd: readOnly ? null : _add,
          onImport: readOnly
              ? null
              : () => unawaited(
                  Navigator.of(context).push(
                    ApPageRoute<void>(builder: (_) => const TransferScreen()),
                  ),
                ),
        ),
      ],
    ),
  );

  Widget _pane() {
    final current = _current;
    if (current == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            trKey('uiAppTxPickOne'),
            textAlign: TextAlign.center,
            style: ApType.body.copyWith(color: context.ap.text3),
          ),
        ),
      );
    }
    return TxDetailView(
      key: ValueKey(current.id),
      transaction: current,
      refs: _refs,
      linkedOf: _store.linkedOf,
      onChanged: _changed,
      onClose: () => setState(() => _current = null),
    );
  }
}
