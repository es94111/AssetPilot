import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'tx_day.dart';
import 'tx_filter.dart';
import 'tx_header.dart';
import 'tx_refs.dart';
import 'tx_row.dart';
import 'tx_store.dart';
import 'tx_swipe.dart';

/// 交易清單的捲動區：上面放 [header]，下面依日期一天一張卡，捲到底自動載入。
class TxList extends StatefulWidget {
  const TxList({
    super.key,
    required this.store,
    required this.refs,
    required this.header,
    required this.selected,
    required this.current,
    required this.readOnly,
    required this.monthly,
    required this.onRefresh,
    required this.onOpen,
    required this.onSelect,
    required this.onCategory,
    required this.onDelete,
    required this.onFilter,
    this.onAdd,
    this.selecting = false,
    this.newcomer,
  });

  final TxStore store;
  final TxRefs? refs;
  final List<Widget> header;

  /// 多選中的識別碼，空的就是一般瀏覽。
  final Set<String> selected;

  /// 平板右邊正在看的那一筆。
  final Txn? current;
  final bool readOnly;

  /// 清單最後面要不要有「看上個月」。
  final bool monthly;
  final Future<void> Function() onRefresh;
  final ValueChanged<Txn> onOpen;
  final ValueChanged<Txn> onSelect;
  final ValueChanged<Txn> onCategory;
  final ValueChanged<Txn> onDelete;
  final ValueChanged<TxFilter> onFilter;

  /// 空的月份放「記一筆」。
  final VoidCallback? onAdd;

  /// 按了「選取」，可能還沒選任何一筆。
  final bool selecting;

  /// 整本帳還沒有交易時，取代全部內容。
  final Widget? newcomer;

  @override
  State<TxList> createState() => TxListState();
}

class TxListState extends State<TxList> with TickerProviderStateMixin {
  final _open = ValueNotifier<String?>(null);

  TxStore get _store => widget.store;

  /// 整份清單各共用一個，不替每一列都建立。
  late final _leave = AnimationController(vsync: this, duration: ApTime.expand);
  late final _glow = apGlowController(this)..addStatusListener(_onGlow);

  /// 讓位在標示的最前面 200 毫秒做完。
  late final _enter = _glow.drive(
    CurveTween(
      curve: Interval(
        0,
        ApTime.expand.inMilliseconds / ApTime.mark.inMilliseconds,
        curve: ApTime.ease,
      ),
    ),
  );
  Set<String> _leaving = const {}, _entering = const {}, _fresh = const {};
  Set<String> _known = const {};

  @override
  void initState() {
    super.initState();
    _store.addListener(_onStore);
  }

  @override
  void dispose() {
    _store.removeListener(_onStore);
    _leave.dispose();
    _glow.dispose();
    _open.dispose();
    super.dispose();
  }

  /// 剛記好的、剛改好的在哪裡：底色亮 1.6 秒，新的那一列先讓出位置。
  void _onStore() {
    final before = _known;
    _known = {for (final item in _store.items) item.id};
    if (identical(_store.fresh, _fresh)) return;
    _fresh = _store.fresh;
    _entering = _fresh.difference(before);
    if (_fresh.isNotEmpty) _glow.forward(from: 0);
  }

  void _onGlow(AnimationStatus status) {
    if (!status.isCompleted) return;
    setState(() => _entering = _fresh = _store.fresh = const {});
  }

  /// 伺服器確認刪掉以後呼叫：這幾列馬上看不到，空出來的位置 200 毫秒收起來。
  Future<void> collapse(List<Txn> gone) async {
    final ids = {
      for (final item in _store.items)
        if (gone.any((tx) => txSameGroup(item, tx))) item.id,
    };
    if (ids.isEmpty) return;
    if (!MediaQuery.disableAnimationsOf(context)) {
      // 前一批還在收。它們已經看不到了，直接拿掉；不然動畫換給這一批用時，會跑回畫面上。
      if (_leaving.isNotEmpty) _store.drop(_leaving);
      setState(() => _leaving = ids);
      try {
        await _leave.forward(from: 0).orCancel;
      } on TickerCanceled {
        return; // 後面又刪了一批，已經由它拿掉，或離開了這一頁
      }
      _leaving = const {};
    }
    _store.drop(ids);
  }

  /// 外面這一層一直都在：動完才拿掉的話，正在按的、剛左滑打開的會被重設。
  Widget _moving(String id, Widget row) {
    final still = MediaQuery.disableAnimationsOf(context);
    final leaving = _leaving.contains(id);
    return SizeTransition(
      sizeFactor: leaving
          ? ReverseAnimation(_leave.drive(CurveTween(curve: ApTime.ease)))
          : _entering.contains(id) && !still
          ? _enter
          : kAlwaysCompleteAnimation,
      alignment: Alignment.topCenter,
      child: leaving ? Visibility.maintain(visible: false, child: row) : row,
    );
  }

  bool _onScroll(Notification notification) {
    final metrics = switch (notification) {
      ScrollStartNotification(:final metrics) => metrics,
      ScrollUpdateNotification(:final metrics) => metrics,
      ScrollMetricsNotification(:final metrics) => metrics,
      _ => null,
    };
    if (metrics == null || metrics.axis != Axis.vertical) return false;
    if (notification is ScrollStartNotification) _open.value = null;
    if (metrics.extentAfter < 800 && _store.moreError == null) {
      final binding = WidgetsBinding.instance;
      if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
        // 排版途中不能改狀態，等這一格畫完。
        binding.addPostFrameCallback((_) {
          if (mounted) _store.more();
        });
      } else {
        _store.more();
      }
    }
    return false;
  }

  List<Txn>? _grouped;
  bool? _groupedByDay;
  Map<String, List<Txn>> _byDay = const {};

  /// 依日期分組，依金額排序時全部放在同一組。舊的伺服器會把一筆轉帳回成轉出、轉入兩筆，只留先出現的那一筆。
  Map<String, List<Txn>> _days() {
    final byDay = _store.filter.byDay;
    if (identical(_grouped, _store.items) && _groupedByDay == byDay) {
      return _byDay;
    }
    final shown = <String>{};
    final days = <String, List<Txn>>{};
    for (final item in _store.items) {
      if (item.isTransfer && shown.contains(item.linkedId)) continue;
      if (shown.add(item.id)) {
        (days[byDay ? item.date : ''] ??= []).add(item);
      }
    }
    _grouped = _store.items;
    _groupedByDay = byDay;
    return _byDay = days;
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _store, builder: _content);

  Widget _content(BuildContext context, Widget? _) {
    final refs = widget.refs;
    final ready = _store.loaded && refs != null;
    final failed = _store.error != null;
    final summary = _store.summary;
    final days = ready && !failed ? _days() : const <String, List<Txn>>{};
    final dim = _store.loading ? .45 : 1.0;
    final newcomer = ready && !failed && _store.blank ? widget.newcomer : null;
    return ApRefresh(
      onRefresh: widget.onRefresh,
      child: NotificationListener<Notification>(
        onNotification: _onScroll,
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (newcomer != null)
              SliverToBoxAdapter(child: newcomer)
            else
              SliverList.list(children: widget.header),
            if (newcomer != null)
              const SliverToBoxAdapter()
            else if (failed && !_store.loading)
              SliverFillRemaining(
                hasScrollBody: false,
                child: ApErrorState(onRetry: () => widget.onRefresh()),
              )
            else if (!ready)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 72, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: ApCard(
                    padding: EdgeInsets.zero,
                    child: ApSkeleton.rows(count: 6),
                  ),
                ),
              )
            else ...[
              if (summary != null &&
                  days.isNotEmpty &&
                  _store.filter.type != 'transfer')
                SliverToBoxAdapter(
                  child: AnimatedOpacity(
                    opacity: dim,
                    duration: apTime(context, ApTime.toggle),
                    child: TxTotals(summary, type: _store.filter.type),
                  ),
                ),
              if (days.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _store.loading ? null : _empty(),
                ),
              SliverAnimatedOpacity(
                opacity: dim,
                duration: apTime(context, ApTime.toggle),
                sliver: _store.filter.byDay
                    ? TxDays(
                        dates: days.keys.toList(),
                        rowsOf: (date) => days[date]!.length,
                        builder: (date) => _day(date, days[date]!, refs),
                      )
                    : _flat(days[''] ?? const [], refs),
              ),
              if (days.isNotEmpty) SliverToBoxAdapter(child: _footer()),
            ],
            SliverToBoxAdapter(
              child: SizedBox(height: ApScaffold.bottomPadding(context)),
            ),
          ],
        ),
      ),
    );
  }

  bool get _selecting => widget.selecting || widget.selected.isNotEmpty;

  /// 不分日期的一張卡，每一列自己寫日期。
  Widget _flat(List<Txn> items, TxRefs refs) {
    final today = txToday();
    return TxCard(
      count: items.length,
      row: (index) {
        final item = items[index], day = DateTime.tryParse(item.date);
        return _row(
          item,
          refs,
          _selecting,
          date: day == null ? item.date : txShortDate(day, today),
        );
      },
    );
  }

  Widget _day(String date, List<Txn> items, TxRefs refs) {
    final selecting = _selecting;
    final expense = _store.dayExpenses[date] ?? 0;
    return TxDay(
      date: DateTime.tryParse(date) ?? txToday(),
      today: txToday(),
      expense: expense > 0 ? expense : null,
      count: items.length,
      row: (index) => _row(items[index], refs, selecting),
    );
  }

  Widget _row(Txn item, TxRefs refs, bool selecting, {String? date}) =>
      _moving(item.id, _swipe(item, refs, selecting, date: date));

  Widget _swipe(Txn item, TxRefs refs, bool selecting, {String? date}) =>
      TxSwipe(
        key: ValueKey(item.id),
        id: item.id,
        open: _open,
        actions: widget.readOnly || selecting
            ? const []
            : [
                if (!item.isTransfer && !item.isFxFee)
                  TxSwipeAction(
                    icon: ApIcons.shapes,
                    label: trKey('uiAppTxChangeCategory'),
                    onPressed: () => widget.onCategory(item),
                  ),
                TxSwipeAction(
                  icon: ApIcons.trash2,
                  label: trKey('commonDelete'),
                  danger: true,
                  onPressed: () => widget.onDelete(item),
                ),
              ],
        child: TxRow(
          tx: item,
          refs: refs,
          selecting: selecting,
          selected: widget.selected.contains(item.id),
          // 轉帳的兩邊是同一列。
          current:
              item.id == widget.current?.id ||
              (item.isTransfer &&
                  widget.current != null &&
                  txSameGroup(item, widget.current!)),
          signed: _store.filter.accountId.isNotEmpty,
          glow: _fresh.contains(item.id) ? _glow : null,
          date: date,
          onTap: () => selecting ? widget.onSelect(item) : widget.onOpen(item),
          onLongPress: widget.readOnly ? null : () => widget.onSelect(item),
        ),
      );

  Widget _empty() {
    final filter = _store.filter;
    final month = filter.month;
    if (filter.keyword.isNotEmpty && filter.hasDates) {
      return ApEmptyState(
        title: trKey('uiAppTxNoMatch'),
        message: trKey('uiAppTxNoMatchIn', {
          'date': filter.dateLabel(txToday()),
          'keyword': filter.keyword,
        }),
        actionLabel: trKey('uiAppTxSearchAll'),
        onAction: () => widget.onFilter(filter.withDates(null, null)),
      );
    }
    if (filter.narrowed || (filter.hasDates && month == null)) {
      return ApEmptyState(
        title: trKey('uiAppTxNoMatch'),
        message: filter.keyword.isEmpty
            ? trKey('uiAppTxNoMatchHint')
            : trKey('uiAppTxNoMatchKeyword', {'keyword': filter.keyword}),
        actionLabel: trKey('uiAppTxClearFilters'),
        onAction: () => widget.onFilter(const TxFilter()),
      );
    }
    // 檢視者不能記帳，只說還沒有。
    final add = widget.readOnly || widget.onAdd == null
        ? null
        : ApButton(
            label: trKey('mobileLegacyAddTransaction'),
            icon: ApIcons.plus,
            onPressed: widget.onAdd,
          );
    if (month == null) {
      return ApEmptyState(title: trKey('uiAppTxEmpty'), action: add);
    }
    return ApEmptyState(
      title: trKey('uiAppTxEmptyMonth', {'month': filter.dateLabel(txToday())}),
      action: Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        children: [
          ?add,
          ApButton.outline(
            label: _previousName(month),
            onPressed: () => _previousMonth(month),
          ),
        ],
      ),
    );
  }

  /// 「看 11 月」
  String _previousName(DateTime month) {
    final before = DateTime(month.year, month.month - 1);
    final year = before.year == txToday().year ? '' : '${before.year} 年 ';
    return trKey('uiTxSeeMonth', {'month': '$year${before.month}'});
  }

  void _previousMonth(DateTime month) {
    final previous = TxFilter.month(DateTime(month.year, month.month - 1));
    widget.onFilter(_store.filter.withDates(previous.from, previous.to));
  }

  /// 筆數寫在清單上面，這裡只有接下來要看的。
  Widget _footer() {
    final month = _store.filter.month;
    final style = ApType.sub.copyWith(color: context.ap.text3);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: ApLayout.touch),
        child: Center(
          child: _store.moreError != null
              ? Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(trKey('uiAppTxMoreFailed'), style: style),
                    ApButton.text(
                      label: trKey('uiAppRetry'),
                      onPressed: _store.more,
                    ),
                  ],
                )
              : _store.hasMore
              ? Text(trKey('uiAppTxLoadingMore'), style: style)
              : widget.monthly && month != null
              ? ApButton.text(
                  label: _previousName(month),
                  onPressed: () => _previousMonth(month),
                )
              : null,
        ),
      ),
    );
  }
}
