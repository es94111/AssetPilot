import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'exact.dart';
import 'invest_models.dart';
import 'invest_store.dart';
import 'invest_text.dart';
import 'section_slivers.dart';
import 'trade_filter.dart' show matchesStock;

enum _By { stock, year, sale }

/// 已賣出損益：依個股、年份，或一筆一筆看。
class ProfitTab extends StatefulWidget {
  const ProfitTab({
    super.key,
    required this.store,
    required this.query,
    required this.onOpen,
  });

  final InvestStore store;
  final String query;
  final ValueChanged<Holding> onOpen;

  @override
  State<ProfitTab> createState() => _ProfitTabState();
}

class _ProfitTabState extends State<ProfitTab> {
  _By _by = _By.stock;

  /// null 是全部的年份。
  int? _year;

  InvestStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _store.need([_store.sales]);
  }

  @override
  Widget build(BuildContext context) => InvestTabView(
    key: const ValueKey('invest-profit'),
    store: _store,
    sections: [_store.sales],
    slivers: _content,
  );

  List<Widget> _content(BuildContext context) {
    final all = _store.sales.data!;
    if (all.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ApEmptyState(
            title: investText('NoSales'),
            message: _store.readOnly ? null : investText('NoSalesHint'),
          ),
        ),
      ];
    }
    final years = {for (final s in all) s.year}.toList()
      ..sort((a, b) => b - a);
    final year = _by == _By.year ? null : _year;
    final matched = [
      for (final s in all)
        if (matchesStock(widget.query, s.name, s.symbol)) s,
    ];
    final sales = [
      for (final s in matched)
        if (year == null || s.year == year) s,
    ];
    final thisYear = _store.today.year;
    final current = year == thisYear
        ? null
        : SaleTotal([
            for (final s in matched)
              if (s.year == thisYear) s,
          ]);
    return [
      SliverToBoxAdapter(child: _header(context, sales, years, year, current)),
      if (sales.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: ApEmptyState(title: investText('NoMatch')),
        )
      else
        switch (_by) {
          _By.stock => _group(sales, (s) => s.stockId, _stockRow),
          _By.year => _group(sales, (s) => '${s.year}', _yearRow),
          _By.sale => CardListSliver(
            count: sales.length,
            row: (index) => _saleRow(sales[index]),
          ),
        },
    ];
  }

  Widget _header(
    BuildContext context,
    List<StockSale> sales,
    List<int> years,
    int? year,
    SaleTotal? current,
  ) {
    final p = context.ap;
    final total = SaleTotal(sales);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            year == null
                ? investText('Realized')
                : investText('RealizedIn', {'year': year}),
            style: ApType.body.copyWith(
              fontWeight: FontWeight.w500,
              color: p.text2,
            ),
          ),
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ProfitMoney(
                total.profit,
                style: ApType.amountLarge.copyWith(
                  fontSize: 40,
                  height: 46 / 40,
                ),
                fit: true,
              ),
              if (total.rate != null) ApChange(percent: total.rate, tag: true),
            ],
          ),
          Text(
            investText('RealizedHint'),
            style: ApType.sub.copyWith(color: p.text2),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 20,
            runSpacing: 2,
            children: [
              if (current != null)
                _fact(
                  context,
                  trKey('uiInvestSoldThisYear'),
                  ProfitMoney(current.profit),
                ),
              _fact(
                context,
                trKey('uiInvestSoldCount'),
                Text(investText('CountRecords', {'count': sales.length})),
              ),
            ],
          ),
          if (total.missing.isNotEmpty)
            InvestNote(
              investText('MissingRateNote', {
                'currency': total.missing.join('、'),
              }),
              warn: true,
            ),
          const SizedBox(height: 12),
          ApSegmented<_By>(
            options: [
              (_By.stock, investText('ByStock')),
              (_By.year, investText('ByYear')),
              (_By.sale, investText('BySale')),
            ],
            value: _by,
            onChanged: (by) => setState(() => _by = by),
          ),
          if (_by != _By.year && years.length > 1)
            Wrap(
              spacing: 8,
              children: [
                ApChip(
                  label: investText('AllYears'),
                  selected: _year == null,
                  onTap: () => setState(() => _year = null),
                ),
                for (final y in years)
                  ApChip(
                    label: '$y',
                    selected: _year == y,
                    onTap: () => setState(() => _year = y),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  static Widget _fact(BuildContext context, String label, Widget value) =>
      MergeSemantics(
        child: Wrap(
          spacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(label, style: ApType.sub.copyWith(color: context.ap.text2)),
            DefaultTextStyle.merge(
              style: ApType.body.copyWith(fontWeight: FontWeight.w600),
              child: value,
            ),
          ],
        ),
      );

  Widget _group(
    List<StockSale> sales,
    String Function(StockSale sale) keyOf,
    Widget Function(List<StockSale> sales, SaleTotal total) row,
  ) {
    final groups = <String, List<StockSale>>{};
    for (final s in sales) {
      (groups[keyOf(s)] ??= []).add(s);
    }
    final rows = [for (final list in groups.values) (list, SaleTotal(list))];
    // 個股賺最多的在前、賠最多的在後；年份維持新的在前。
    if (_by == _By.stock) {
      rows.sort((a, b) => (b.$2.profit ?? 0).compareTo(a.$2.profit ?? 0));
    }
    return CardListSliver(
      count: rows.length,
      row: (index) => row(rows[index].$1, rows[index].$2),
    );
  }

  Widget _stockRow(List<StockSale> sales, SaleTotal total) {
    final first = sales.first;
    final stock = _store.stock(first.stockId);
    return ApRow(
      title: first.name.isEmpty ? first.symbol : first.name,
      subtitle:
          '${first.symbol}・${investText('SoldTimes', {'count': sales.length})}',
      amount: _amount(total, first.currency),
      note: total.rate == null ? null : ApChange(percent: total.rate),
      onTap: stock == null ? null : () => widget.onOpen(stock),
    );
  }

  Widget _yearRow(List<StockSale> sales, SaleTotal total) => ApRow(
    title: investText('Year', {'year': sales.first.year}),
    subtitle: investText('SoldTimes', {'count': sales.length}),
    amount: _amount(total, 'TWD'),
    note: total.rate == null ? null : ApChange(percent: total.rate),
    chevron: true,
    onTap: () => setState(() {
      _year = sales.first.year;
      _by = _By.stock;
    }),
  );

  Widget _saleRow(StockSale s) {
    final stock = _store.stock(s.stockId);
    return ApRow(
      title: s.name.isEmpty ? s.symbol : s.name,
      subtitle: [
        shortDay(s.day, _store.today),
        investText('SoldShares', {'count': sharesText(s.shares)}),
        '@ ${dealPriceText(s.price, s.currency)}',
      ].join('・'),
      amount: _amount(SaleTotal([s]), s.currency),
      note: s.returnRate == null || (s.cost ?? 0) <= 0
          ? null
          : ApChange(percent: s.returnRate),
      onTap: stock == null ? null : () => widget.onOpen(stock),
    );
  }

  /// 沒有匯率時寫原幣。
  static Widget _amount(SaleTotal total, String currency) =>
      total.profit == null
      ? ProfitMoney(total.own, currency: currency)
      : ProfitMoney(total.profit);
}

/// 好幾筆賣出的合計。
class SaleTotal {
  SaleTotal(List<StockSale> sales) {
    var twd = 0, known = 0;
    var gain = Exact.zero, cost = Exact.zero;
    final currencies = <String>{};
    for (final s in sales) {
      currencies.add(s.currency);
      gain += Exact.of(s.profit);
      cost += Exact.of(s.cost ?? 0);
      final value = s.currency == 'TWD' ? s.profit : s.profitTwd;
      if (value == null) {
        missing.add(s.currency);
      } else {
        twd += value.round();
        known++;
      }
    }
    profit = known == 0 ? null : twd;
    // 不同幣別的成本不能直接相加，就不寫報酬率。
    if (currencies.length == 1) {
      own = gain.toNum();
      rate = cost.isPositive ? gain.toNum() / cost.toNum() * 100 : null;
    }
  }

  /// 台幣，每一筆取整數後相加，和清單對得上。都沒有匯率時是 null。
  late final num? profit;

  /// 原幣合計，只有一種幣別時才有。
  num? own;
  num? rate;
  final missing = <String>{};
}
