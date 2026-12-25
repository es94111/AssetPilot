import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import 'allocation_card.dart';
import 'holding_row.dart';
import 'holdings_view.dart';
import 'invest_actions.dart';
import 'invest_models.dart';
import 'invest_store.dart';
import 'invest_text.dart';
import 'portfolio_header.dart';
import 'return_sheet.dart';
import 'section_slivers.dart';

/// 持股分頁：總市值、今天漲跌、總報酬與清單。
class HoldingsTab extends StatefulWidget {
  const HoldingsTab({
    super.key,
    required this.store,
    required this.query,
    required this.current,
    required this.onOpen,
    required this.onPart,
    required this.onSettings,
  });

  final InvestStore store;

  /// 搜尋的文字，空的就是全部。
  final String query;

  /// 平板右邊正在看的那一檔。
  final String? current;
  final ValueChanged<Holding> onOpen;

  /// 從總報酬的算式去看已賣出或股利的明細。
  final ValueChanged<ReturnPart> onPart;
  final VoidCallback onSettings;

  @override
  State<HoldingsTab> createState() => _HoldingsTabState();
}

class _HoldingsTabState extends State<HoldingsTab> {
  HoldingsView _view = const HoldingsView();
  bool _showSold = false;
  bool _updating = false;

  InvestStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    unawaited(
      HoldingsView.load().then((view) {
        if (mounted) setState(() => _view = view);
      }),
    );
  }

  void _setView(HoldingsView view) {
    setState(() => _view = view);
    unawaited(view.save());
  }

  Future<void> _pickSort() async {
    final picked = await apPickOption<HoldingSort>(
      context,
      title: investText('SortTitle'),
      value: _view.sort,
      options: [
        for (final sort in HoldingSort.values)
          ApOption(
            sort,
            _sortName(sort),
            detail: sort == _view.sort
                ? investText('SortAgain', {'order': _order})
                : null,
          ),
      ],
    );
    if (picked != null) {
      _setView(
        HoldingsView(
          figure: _view.figure,
          sort: picked.value,
          // 再選一次同一個就反過來。
          reverse: picked.value == _view.sort && !_view.reverse,
        ),
      );
    }
  }

  void _switchFigure() => _setView(
    HoldingsView(
      figure: _view.figure == HoldingFigure.profit
          ? HoldingFigure.day
          : HoldingFigure.profit,
      sort: _view.sort,
      reverse: _view.reverse,
    ),
  );

  static String _sortName(HoldingSort sort) => investText(switch (sort) {
    HoldingSort.value => 'MarketValue',
    HoldingSort.profit => 'ProfitTab',
    HoldingSort.rate => 'ReturnRate',
    HoldingSort.day => 'DayChange',
    HoldingSort.symbol => 'Symbol',
  });

  /// 代號預設由小到大，其他由大到小。
  bool get _rising => _view.reverse != (_view.sort == HoldingSort.symbol);
  String get _order => investText(_rising ? 'Rising' : 'Falling');

  Future<void> _openReturn(Portfolio portfolio) async {
    final part = await showReturnSheet(context, portfolio);
    if (part != null && part != ReturnPart.profit) widget.onPart(part);
  }

  Future<void> _updatePrices() async {
    if (_updating) return;
    setState(() => _updating = true);
    await updatePrices(context, _store.portfolio.data?.stocks ?? const []);
    if (mounted) setState(() => _updating = false);
  }

  @override
  Widget build(BuildContext context) => InvestTabView(
    key: const ValueKey('invest-holdings'),
    store: _store,
    sections: [_store.portfolio],
    slivers: _content,
  );

  List<Widget> _content(BuildContext context) {
    final portfolio = _store.portfolio.data!;
    final readOnly = _store.readOnly;
    if (portfolio.stocks.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ApEmptyState(
            title: investText(readOnly ? 'EmptyReadOnly' : 'Empty'),
            message: readOnly ? null : investText('EmptyHint'),
            actionLabel: readOnly ? null : investText('FirstBuy'),
            onAction: () => recordTrade(context, _store),
          ),
        ),
      ];
    }
    final searching = widget.query.trim().isNotEmpty;
    List<Holding> pick(List<Holding> from) => [
      for (final s in from)
        if (!searching || s.matches(widget.query)) s,
    ];
    final held = _view.order(pick(portfolio.held));
    final sold = pick(portfolio.sold);
    return [
      if (!searching)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          sliver: SliverToBoxAdapter(
            child: PortfolioHeader(
              portfolio: portfolio,
              today: _store.today,
              asking: _store.askingDay,
              onReturn: () => _openReturn(portfolio),
              refresh: readOnly
                  ? null
                  : HeadingButton(
                      icon: ApIcons.refreshCw,
                      label: investText(
                        _updating ? 'UpdatingPrices' : 'UpdatePrices',
                      ),
                      semantics: investText(
                        _updating ? 'UpdatingPrices' : 'UpdatePrices',
                      ),
                      onTap: _updatePrices,
                    ),
            ),
          ),
        ),
      if (portfolio.held.isEmpty && !searching)
        SliverToBoxAdapter(child: _noneHeld(readOnly)),
      if (held.isNotEmpty) ...[
        SliverToBoxAdapter(child: _heading(held.length)),
        CardListSliver(
          count: held.length,
          row: (index) => HoldingRow(
            key: ValueKey(held[index].id),
            stock: held[index],
            today: _store.today,
            stale: portfolio.staleSince(held[index], _store.today),
            day: portfolio.dayDate,
            figure: _view.figure,
            selected: held[index].id == widget.current,
            onTap: () => widget.onOpen(held[index]),
          ),
        ),
      ],
      if (searching && held.isEmpty && sold.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: ApEmptyState(
            title: investText('NoMatch'),
            message: investText('NoMatchHint', {'query': widget.query.trim()}),
          ),
        ),
      if (!searching && held.any((s) => s.valueTwd != null))
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
          sliver: SliverToBoxAdapter(
            child: AllocationCard(held: held, onOpen: widget.onOpen),
          ),
        ),
      if (sold.isNotEmpty) ..._sold(sold, searching || held.isEmpty),
      if (!searching) SliverToBoxAdapter(child: _settings()),
    ];
  }

  /// 都賣光了。
  Widget _noneHeld(bool readOnly) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
    child: ApCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Text(investText('NotHeld'), style: ApType.section),
          if (!readOnly) ...[
            const SizedBox(height: 12),
            ApButton.outline(
              label: investText('RecordBuy'),
              onPressed: () => recordTrade(context, _store),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _heading(int count) => SectionHeading(
    investText('Holdings'),
    count: investText('StockCount', {'count': count}),
    trailing: [
      HeadingButton(
        icon: ApIcons.arrowLeftRight,
        label: investText(
          _view.figure == HoldingFigure.profit ? 'SeePrice' : 'SeeProfit',
        ),
        semantics: investText(
          _view.figure == HoldingFigure.profit ? 'SeePrice' : 'SeeProfit',
        ),
        onTap: _switchFigure,
      ),
      HeadingButton(
        icon: _rising
            ? ApIcons.arrowUpNarrowWide
            : ApIcons.arrowDownWideNarrow,
        label: _sortName(_view.sort),
        semantics: investText('SortIs', {
          'name': _sortName(_view.sort),
          'order': _order,
        }),
        onTap: _pickSort,
      ),
    ],
  );

  /// 已經賣光的收起來，想看再打開。
  List<Widget> _sold(List<Holding> sold, bool open) => [
    SliverToBoxAdapter(
      child: SectionHeading(
        investText('SoldOut', {'count': sold.length}),
        trailing: [
          if (!open)
            HeadingButton(
              icon: _showSold ? ApIcons.chevronUp : ApIcons.chevronDown,
              label: investText(_showSold ? 'Hide' : 'Show'),
              semantics: investText(_showSold ? 'HideSold' : 'ShowSold'),
              onTap: () => setState(() => _showSold = !_showSold),
            ),
        ],
      ),
    ),
    if (open || _showSold)
      CardListSliver(
        count: sold.length,
        row: (index) => SoldRow(
          key: ValueKey(sold[index].id),
          stock: sold[index],
          selected: sold[index].id == widget.current,
          onTap: () => widget.onOpen(sold[index]),
        ),
      ),
  ];

  Widget _settings() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
    child: ApCard.rows(
      rows: [
        ApRow(
          title: investText('Settings'),
          subtitle: investText('SettingsHint'),
          chevron: true,
          onTap: widget.onSettings,
        ),
      ],
    ),
  );
}

/// 清單上方的搜尋框，每個分頁共用。
class InvestSearchBox extends StatelessWidget {
  const InvestSearchBox({
    super.key,
    required this.controller,
    required this.onChanged,
    this.autofocus = true,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  /// 按了放大鏡才打開的，打開就可以打字。
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: ApSearchField(
      label: investText('Search'),
      controller: controller,
      autofocus: autofocus,
      onChanged: onChanged,
    ),
  );
}
