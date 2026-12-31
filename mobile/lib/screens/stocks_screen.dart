import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../ui/ui.dart';
import 'ledger_title.dart';
import 'stock_settings_screen.dart';
import 'stocks/dividends_tab.dart';
import 'stocks/holdings_tab.dart';
import 'stocks/invest_actions.dart';
import 'stocks/invest_models.dart';
import 'stocks/invest_store.dart';
import 'stocks/invest_text.dart';
import 'stocks/invest_title.dart';
import 'stocks/performance_tab.dart';
import 'stocks/plans_tab.dart';
import 'stocks/profit_tab.dart';
import 'stocks/return_sheet.dart';
import 'stocks/stock_body.dart';
import 'stocks/trade_list.dart';
import 'stocks/trade_selection.dart';
import 'stocks/trades_tab.dart';
import 'transactions/tx_selection_bar.dart' show TxNavCover;

enum StocksTab { holdings, trades, dividends, profit, performance, plans }

/// 投資：持股、交易、股利、損益、績效、定期定額。
///
/// 寬度夠時，持股分頁左邊是清單、右邊是個股。
class StocksScreen extends StatefulWidget {
  const StocksScreen({super.key, this.tab = StocksTab.holdings});

  /// 打開時先看哪一個分頁。
  final StocksTab tab;

  @override
  State<StocksScreen> createState() => _StocksScreenState();
}

class _StocksScreenState extends State<StocksScreen> {
  /// 內容寬度到這裡才分兩欄，和交易清單相同。
  static const _splitWidth = 700.0;

  final _store = InvestStore();
  late final _trades = TradeList(_store);
  final _search = TextEditingController();
  late StocksTab _tab = widget.tab;
  bool _searching = false;
  bool _split = false;

  /// 右半邊正在看的那一檔。沒有選過時看市值最大的。
  String? _picked;

  @override
  void initState() {
    super.initState();
    _store.start();
  }

  @override
  void dispose() {
    _search.dispose();
    _trades.dispose();
    _store.dispose();
    super.dispose();
  }

  String? get _current {
    final portfolio = _store.portfolio.data;
    if (portfolio == null || portfolio.stocks.isEmpty) return null;
    if (portfolio.byId.containsKey(_picked)) return _picked;
    if (portfolio.held.isEmpty) return portfolio.stocks.first.id;
    return portfolio.held
        .reduce((a, b) => (b.valueTwd ?? 0) > (a.valueTwd ?? 0) ? b : a)
        .id;
  }

  void _open(Holding stock) {
    if (_split) {
      return setState(() {
        _picked = stock.id;
        _tab = StocksTab.holdings;
      });
    }
    // 蓋住底部導覽，個股的內容才放得下。
    unawaited(
      Navigator.of(context, rootNavigator: true).push<void>(
        ApPageRoute(
          builder: (_) => StockPage(store: _store, stockId: stock.id),
        ),
      ),
    );
  }

  void _openSettings() => unawaited(
    Navigator.of(
      context,
      rootNavigator: true,
    ).push<void>(ApPageRoute(builder: (_) => const StockSettingsScreen())),
  );

  void _show(StocksTab tab) => setState(() {
    // 在交易分頁打了字再換到別頁，搜尋框要跟著打開，才知道為什麼只剩幾檔。
    if (_search.text.trim().isNotEmpty) _searching = true;
    // 離開交易分頁，條件和選取都不留著。
    if (tab != _tab) _trades.clear();
    _tab = tab;
  });

  void _toggleSearch() => setState(() {
    _searching = !_searching;
    _clearSearch();
  });

  void _clearSearch() {
    _search.clear();
    _trades.search('');
  }

  void _onSearch(String text) => setState(() => _trades.search(text));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _store,
      _trades,
      // 股數和百分比的隱藏不在金額元件裡，整頁一起換。
      amountsHidden,
      ApiClient.instance.activeLedgerReadOnlyChanges,
    ]),
    builder: (context, _) {
      final picking = _tab == StocksTab.trades && _trades.picking;
      return PopScope(
        // 多選中按返回，是離開多選。
        canPop: !picking,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _trades.stop();
        },
        child: Builder(builder: (context) => _page(context, picking)),
      );
    },
  );

  Widget _page(BuildContext context, bool picking) {
    final covers = TxNavCover.applies(context);
    final bar = picking
        ? TradePickBar(
            list: _trades,
            onDelete: () => deletePicked(context, _store, _trades),
          )
        : null;
    return TxNavCover(
      bar: covers ? bar : null,
      child: ApScaffold(
        titleWidget: picking
            ? LedgerTitle(
                canSwitch: false,
                child: TradePickTitle(_trades.picked),
              )
            : InvestTitle(readOnly: _store.readOnly),
        actions: picking
            ? [
                ApIconButton(
                  icon: ApIcons.x,
                  label: trKey('uiInvestTradesStop'),
                  onPressed: _trades.stop,
                ),
              ]
            : _actions(),
        bottom: bar == null || covers
            ? null
            : ApCard(padding: const EdgeInsets.all(4), child: bar),
        body: LayoutBuilder(
          builder: (context, box) {
            _split = box.maxWidth >= _splitWidth;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ApTabs(
                  labels: [
                    for (final tab in StocksTab.values)
                      switch (tab) {
                        StocksTab.holdings => investText('Holdings'),
                        StocksTab.trades => investText('Trades'),
                        StocksTab.dividends => investText('Dividends'),
                        StocksTab.profit => investText('ProfitTab'),
                        StocksTab.performance => trKey(
                          'uiShellTabsPerformance',
                        ),
                        StocksTab.plans => investText('Plans'),
                      },
                  ],
                  index: _tab.index,
                  onChanged: (index) => _show(StocksTab.values[index]),
                ),
                if (_searching && _tab != StocksTab.trades)
                  InvestSearchBox(controller: _search, onChanged: _onSearch),
                Expanded(
                  child: _split && _tab == StocksTab.holdings
                      ? _twoPanes(context, box.maxWidth)
                      : _split
                      ? Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              // 績效有圖也有數字，寬的時候分兩欄。
                              maxWidth: _tab == StocksTab.performance
                                  ? ApLayout.content
                                  : ApLayout.form,
                            ),
                            child: _content(),
                          ),
                        )
                      : _content(),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  List<Widget> _actions() => [
    // 交易分頁的搜尋框一直都在，不用再按一次。
    if (_tab != StocksTab.trades)
      ApIconButton(
        icon: _searching ? ApIcons.searchX : ApIcons.search,
        label: investText(_searching ? 'SearchClose' : 'Search'),
        onPressed: _toggleSearch,
      ),
    const ApHideAmountsButton(),
    if (!_store.readOnly)
      ApIconButton(
        icon: ApIcons.plus,
        label: investText('AddTitle'),
        onPressed: () => showInvestAdd(context, _store),
      ),
  ];

  Widget _content() => switch (_tab) {
    StocksTab.holdings => HoldingsTab(
      store: _store,
      query: _search.text,
      current: _split ? _current : null,
      onOpen: _open,
      onPart: (part) => setState(
        () => _tab = part == ReturnPart.realized
            ? StocksTab.profit
            : StocksTab.dividends,
      ),
      onSettings: _openSettings,
    ),
    StocksTab.trades => TradesTab(
      store: _store,
      list: _trades,
      search: InvestSearchBox(
        controller: _search,
        autofocus: false,
        onChanged: _onSearch,
      ),
      onClear: () => setState(_clearSearch),
    ),
    StocksTab.dividends => DividendsTab(store: _store, query: _search.text),
    StocksTab.profit => ProfitTab(
      store: _store,
      query: _search.text,
      onOpen: _open,
    ),
    StocksTab.performance => PerformanceTab(
      store: _store,
      onHoldings: () => _show(StocksTab.holdings),
    ),
    StocksTab.plans => PlansTab(store: _store, query: _search.text),
  };

  Widget _twoPanes(BuildContext context, double width) {
    final id = _current;
    final stock = id == null ? null : _store.stock(id);
    if (stock == null) return _content();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: (width * .45).clamp(340, 460), child: _content()),
        VerticalDivider(width: 1, color: context.ap.line),
        Expanded(
          // 狀態列只捲左邊的清單。
          child: PrimaryScrollController.none(
            child: ApSwap(
              id: stock.id,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
                    child: Row(
                      children: [
                        Expanded(child: StockTitle(stock: stock)),
                        if (!_store.readOnly)
                          StockMenuButton(store: _store, stock: stock)
                        else
                          const SizedBox(height: ApLayout.touch),
                      ],
                    ),
                  ),
                  Expanded(
                    child: StockBody(
                      key: ValueKey(stock.id),
                      store: _store,
                      stockId: stock.id,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
