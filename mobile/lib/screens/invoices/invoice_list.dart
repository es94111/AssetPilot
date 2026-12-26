import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import '../accounts/account_saver.dart' show readFailure;
import '../settings/settings_notice.dart';
import '../transactions/tx_filter.dart' show txToday;
import 'invoice_match.dart';
import 'invoice_models.dart';
import 'invoice_words.dart';
import 'invoices_store.dart';
import 'sync_card.dart' show invoicePeriods;

/// 分頁、搜尋、期別，和依期別分組的發票。放在頁面的 `CustomScrollView` 裡。
class InvoiceList extends StatefulWidget {
  const InvoiceList({super.key, required this.store});

  final InvoicesStore store;

  @override
  State<InvoiceList> createState() => _InvoiceListState();
}

class _InvoiceListState extends State<InvoiceList> {
  /// 一次多看幾張。全部列出來時，三百張的清單會很難捲。
  static const _step = 50;

  late final _search = TextEditingController(text: widget.store.search);
  int _limit = _step;

  InvoicesStore get _store => widget.store;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _show(
    InvoiceTab tab, {
    String? search,
    String? period,
    bool keepOpen = true,
  }) {
    setState(() => _limit = _step);
    _store.show(tab, search: search, period: period, keepOpen: keepOpen);
  }

  Future<void> _pickPeriod() async {
    final periods = {
      ...recentPeriods(LedgerDate.ymd(txToday()), invoicePeriods),
      for (final invoice in _store.rows) periodOf(invoice.issueDate),
    }.toList()..sort((a, b) => int.parse(b) - int.parse(a));
    final picked = await apPickOption<String>(
      context,
      title: trKey('uiInvoicesPeriodFilter'),
      value: _store.period,
      options: [
        ApOption('', trKey('uiInvoicesEveryPeriod')),
        for (final period in periods) ApOption(period, periodName(period)),
      ],
    );
    if (picked != null && mounted) _show(_store.tab, period: picked.value);
  }

  void _more(int found) {
    final next = _limit + _step;
    setState(() => _limit = next);
    final source = _store.source;
    if (found <= next && !_store.filtered && (source.data?.more ?? false)) {
      source.more();
    }
  }

  @override
  Widget build(BuildContext context) {
    // 按「開始確認」時會清掉搜尋，輸入框要跟著空。
    if (_search.text != _store.search) _search.text = _store.search;
    final source = _store.source;
    final (:period, :search, :filtered) = (
      period: _store.period,
      search: _store.search,
      filtered: _store.filtered,
    );
    final found = [
      for (final invoice in _store.rows)
        if ((period.isEmpty || periodOf(invoice.issueDate) == period) &&
            matchesSearch(invoice, search))
          invoice,
    ];
    final groups = groupByPeriod(found.take(_limit));
    final more = source.data?.more ?? false;
    final reading = source.loading && more;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: _filters(context)),
        if (source.error != null && source.data != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            sliver: SliverToBoxAdapter(
              child: UnreadNotice(
                trKey('uiInvoicesStale'),
                onRetry: source.reload,
              ),
            ),
          ),
        if (filtered && source.data != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  trKey(reading ? 'uiInvoicesSearching' : 'uiInvoicesFound', {
                    'count': found.length,
                  }),
                  style: ApType.body.copyWith(color: context.ap.text2),
                ),
              ),
            ),
          ),
        if (source.data == null)
          SliverToBoxAdapter(
            child: source.error == null
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ApCard(
                      padding: EdgeInsets.zero,
                      child: ApSkeleton.rows(count: 6),
                    ),
                  )
                : ApErrorState(
                    message: readFailure(source.error),
                    onRetry: source.reload,
                  ),
          )
        else if (found.isEmpty && !reading)
          SliverToBoxAdapter(child: _empty()),
        SliverList.builder(
          itemCount: groups.length,
          itemBuilder: (context, index) {
            final group = groups[index];
            return _Group(
              key: ValueKey(group.period),
              period: group.period,
              invoices: group.invoices,
              openId: _store.openId,
              onOpen: _store.open,
            );
          },
        ),
        if (found.length > _limit || (more && !source.loading && !filtered))
          SliverToBoxAdapter(child: _rest(context, found.length)),
      ],
    );
  }

  Widget _filters(BuildContext context) {
    final counts = _store.counts;
    final period = _store.period;
    String label(InvoiceTab tab) {
      final name = trKey(switch (tab) {
        InvoiceTab.todo => 'uiInvoicesTabTodo',
        InvoiceTab.linked => 'uiInvoicesTabLinked',
        InvoiceTab.skipped => 'uiInvoicesTabSkipped',
        InvoiceTab.all => 'uiInvoicesTabAll',
      });
      return counts == null ? name : '$name ${_store.countOf(tab, counts)}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ApTabs(
          labels: [for (final tab in InvoiceTab.values) label(tab)],
          index: _store.tab.index,
          onChanged: (index) =>
              _show(InvoiceTab.values[index], keepOpen: false),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: ApSearchField(
            label: trKey('uiInvoicesSearch'),
            controller: _search,
            onChanged: (text) => _show(_store.tab, search: text),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: ApChip(
              label: period.isEmpty
                  ? trKey('uiInvoicesEveryPeriod')
                  : periodName(period),
              icon: ApIcons.calendarDays,
              dropdown: true,
              selected: period.isNotEmpty,
              onTap: _pickPeriod,
              onRemove: () => _show(_store.tab, period: ''),
            ),
          ),
        ),
      ],
    );
  }

  Widget _empty() {
    if (_store.filtered) {
      return ApEmptyState(
        title: trKey('uiInvoicesEmptyFiltered'),
        action: ApButton.outline(
          label: trKey('uiInvoicesEmptyClear'),
          onPressed: () => _show(_store.tab, search: '', period: ''),
        ),
      );
    }
    final (title, hint) = switch (_store.tab) {
      InvoiceTab.todo when _store.counts?.total == 0 => (
        trKey('uiInvoicesEmptyNothing'),
        trKey('uiInvoicesEmptyNothingHint'),
      ),
      InvoiceTab.todo => (
        trKey('uiInvoicesEmptyTodo'),
        trKey('uiInvoicesEmptyTodoHint'),
      ),
      InvoiceTab.linked => (
        trKey('uiInvoicesEmptyLinked'),
        trKey('uiInvoicesEmptyLinkedHint'),
      ),
      InvoiceTab.skipped => (
        trKey('uiInvoicesEmptySkipped'),
        trKey('uiInvoicesEmptySkippedHint'),
      ),
      InvoiceTab.all => (
        trKey('uiInvoicesEmptyAll'),
        trKey('uiInvoicesEmptyAllHint'),
      ),
    };
    return ApEmptyState(title: title, message: hint);
  }

  Widget _rest(BuildContext context, int found) {
    final counts = _store.counts;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        spacing: 8,
        children: [
          Text(
            trKey('uiInvoicesShown', {
              'count': math.min(found, _limit),
              'total': _store.filtered || counts == null
                  ? found
                  : _store.countOf(_store.tab, counts),
            }),
            textAlign: TextAlign.center,
            style: ApType.sub.copyWith(color: context.ap.text2),
          ),
          ApButton.outline(
            label: trKey('uiInvoicesMore'),
            onPressed: () => _more(found),
          ),
        ],
      ),
    );
  }
}

/// 同一期的發票。
class _Group extends StatelessWidget {
  const _Group({
    super.key,
    required this.period,
    required this.invoices,
    required this.openId,
    required this.onOpen,
  });

  final String period;
  final List<Invoice> invoices;
  final String? openId;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              header: true,
              child: Text(
                periodName(period),
                style: ApType.sub.copyWith(
                  color: p.text2,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          ApCard.rows(
            dividerInset: 16,
            rows: [
              for (final invoice in invoices)
                Semantics(
                  selected: invoice.id == openId ? true : null,
                  child: ColoredBox(
                    color: invoice.id == openId
                        ? p.accentSoft
                        : Colors.transparent,
                    child: ApRow(
                      title: invoice.shop,
                      subtitle:
                          '${invoiceDay(invoice.issueDate)} · '
                          '${invoiceStatus(invoice)}',
                      amount: ApMoney(invoice.total),
                      onTap: () => onOpen(invoice.id),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
