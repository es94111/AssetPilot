import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'invest_actions.dart';
import 'invest_models.dart';
import 'invest_store.dart';
import 'invest_text.dart';
import 'record_rows.dart';
import 'section_slivers.dart';
import 'stock_chart.dart';
import 'stock_figures.dart';
import 'trade_math.dart';

/// 一檔股票的內容。手機是整頁，平板是右半邊。
class StockBody extends StatefulWidget {
  const StockBody({super.key, required this.store, required this.stockId});

  final InvestStore store;
  final String stockId;

  @override
  State<StockBody> createState() => _StockBodyState();
}

class _StockBodyState extends State<StockBody> {
  /// 紀錄先顯示幾筆，按「看全部」再打開。
  static const _few = 5;
  bool _all = false;

  InvestStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _store.need([_store.trades, _store.dividends]);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      final stock = _store.stock(widget.stockId);
      if (stock == null) {
        return Center(
          child: ApEmptyState(
            title: investText('StockGone'),
            message: investText('StockGoneHint'),
          ),
        );
      }
      return ApRefresh(
        onRefresh: _store.refresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              sliver: SliverList.list(children: _top(context, stock)),
            ),
            ..._records(stock),
            SliverToBoxAdapter(
              child: SizedBox(height: ApScaffold.bottomPadding(context)),
            ),
          ],
        ),
      );
    },
  );

  List<Widget> _top(BuildContext context, Holding stock) => [
    if (_store.portfolio.error != null && !_store.portfolio.loading)
      InvestNote(
        trKey('uiAppTxRefreshFailed'),
        icon: ApIcons.cloudOff,
        action: trKey('uiAppRetry'),
        onAction: () => _store.retry([_store.portfolio]),
      ),
    StockHeadline(stock: stock, readOnly: _store.readOnly),
    if (!_store.readOnly) ...[const SizedBox(height: 12), _buttons(stock)],
    const SizedBox(height: 16),
    StockChart(
      key: ValueKey(stock.id),
      stock: stock,
      trades: _store.tradesOf(stock.id),
    ),
    const SizedBox(height: 12),
    StockFigures(
      stock: stock,
      today: _store.today,
      stale: _store.portfolio.data!.staleSince(stock, _store.today),
      share: _store.portfolio.data!.share(stock),
      rate: stock.totalRate(_store.tradesOf(stock.id)),
      sold: stock.realized != 0 || _store.tradesOf(stock.id).any((t) => t.sell),
    ),
  ];

  Widget _buttons(Holding stock) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      ApButton.outline(
        label: investText('RecordBuy'),
        onPressed: () => recordTrade(context, _store, stock: stock),
      ),
      if (stock.held)
        ApButton.outline(
          label: investText('RecordSell'),
          onPressed: () =>
              recordTrade(context, _store, stock: stock, sell: true),
        ),
      ApButton.outline(
        label: investText('RecordDividend'),
        onPressed: () => recordDividend(context, _store, stock: stock),
      ),
    ],
  );

  List<Widget> _records(Holding stock) {
    final sections = [_store.trades, _store.dividends];
    final failed = sections.where((s) => s.data == null && s.error != null);
    if (failed.isNotEmpty) {
      return [
        SliverToBoxAdapter(child: SectionHeading(investText('Records'))),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: InvestNote(
              investText('RecordsFailed'),
              icon: ApIcons.cloudOff,
              action: trKey('uiAppRetry'),
              onAction: () => _store.retry(failed.toList()),
            ),
          ),
        ),
      ];
    }
    if (sections.any((s) => s.data == null)) return const [];
    final trades = _store.tradesOf(stock.id);
    final dividends = _store.dividendsOf(stock.id);
    final paid = {for (final d in dividends) d.id};
    final records = [
      for (final t in trades)
        // 配股和再投資已經寫在股利那一列。
        if (!paid.contains(t.dividendId)) (t.date, t as Object),
      for (final d in dividends) (d.date, d as Object),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    final profits = TradeBook(trades, dividends).profits;
    final count = _all || records.length < _few ? records.length : _few;
    return [
      SliverToBoxAdapter(
        child: SectionHeading(
          investText('Records'),
          count: investText('CountRecords', {'count': records.length}),
        ),
      ),
      if (records.isEmpty)
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverToBoxAdapter(
            child: Text(
              investText('NoRecords'),
              style: ApType.body.copyWith(color: context.ap.text2),
            ),
          ),
        )
      else
        CardListSliver(
          count: count,
          row: (index) => switch (records[index].$2) {
            final StockTrade trade => TradeRow(
              trade: trade,
              today: _store.today,
              named: false,
              profit: profits[trade.id],
              onTap: () => openTrade(context, _store, trade),
            ),
            final StockDividend dividend => DividendRow(
              dividend: dividend,
              today: _store.today,
              named: false,
              onTap: () => openDividend(context, _store, dividend),
            ),
            _ => const SizedBox.shrink(),
          },
        ),
      if (records.length > _few)
        SliverToBoxAdapter(
          child: Center(
            child: ApButton.text(
              label: _all
                  ? investText('Hide')
                  : investText('AllRecords', {'count': records.length}),
              onPressed: () => setState(() => _all = !_all),
            ),
          ),
        ),
    ];
  }
}

/// 個股名稱、代號與標籤。平板右半邊的標題列，手機放進頂欄。
class StockTitle extends StatelessWidget {
  const StockTitle({super.key, required this.stock});

  final Holding stock;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    namesRoute: true,
    child: Text.rich(
      TextSpan(
        text: stock.name,
        children: [
          TextSpan(
            text: ' ${stock.symbol}',
            style: ApType.body.copyWith(
              fontWeight: FontWeight.w500,
              color: context.ap.text2,
            ),
          ),
          // 台股的一般股票最常見，不寫。
          for (final (name, warn) in [
            if (stock.us) ('Us', false),
            if (stock.type == 'etf') ('TaxEtf', false),
            if (stock.type == 'warrant') ('TaxWarrant', false),
            if (stock.delisted) ('Delisted', true),
          ])
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 6),
                // 文字裡的元件會跟著字級放大，這裡不再乘一次。
                child: MediaQuery.withNoTextScaling(
                  child: SmallTag(investText(name), warn: warn),
                ),
              ),
            ),
        ],
      ),
      style: ApType.section,
    ),
  );
}

/// 手機的個股整頁。
class StockPage extends StatelessWidget {
  const StockPage({super.key, required this.store, required this.stockId});

  final InvestStore store;
  final String stockId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([store, amountsHidden]),
    builder: (context, _) {
      final stock = store.stock(stockId);
      return ApScaffold(
        titleWidget: stock == null ? null : StockTitle(stock: stock),
        actions: [
          const ApHideAmountsButton(),
          if (stock != null && !store.readOnly)
            StockMenuButton(store: store, stock: stock),
        ],
        body: StockBody(store: store, stockId: stockId),
      );
    },
  );
}

class StockMenuButton extends StatelessWidget {
  const StockMenuButton({super.key, required this.store, required this.stock});

  final InvestStore store;
  final Holding stock;

  @override
  Widget build(BuildContext context) => ApIconButton(
    icon: ApIcons.ellipsis,
    label: investText('StockMenu', {'name': stock.name}),
    onPressed: () => openStockMenu(context, store, stock),
  );
}
