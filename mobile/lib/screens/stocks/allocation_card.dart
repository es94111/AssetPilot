import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/charts/charts.dart';
import '../../ui/ui.dart';
import 'invest_models.dart';

enum _By { stock, market, type }

/// 持股分布：依個股、市場或類型，各占多少。只算有股價和匯率的，和網頁相同。
class AllocationCard extends StatefulWidget {
  const AllocationCard({super.key, required this.held, required this.onOpen});

  final List<Holding> held;
  final ValueChanged<Holding> onOpen;

  @override
  State<AllocationCard> createState() => _AllocationCardState();
}

class _AllocationCardState extends State<AllocationCard> {
  _By _by = _By.stock;

  static String _market(String market) => trKey(
    market == 'US'
        ? 'featuresStocksCommonMarketUs'
        : 'featuresStocksCommonMarketTaiwan',
  );

  static String _type(String type) => trKey(switch (type) {
    'etf' => 'featuresStocksCommonStockTypeEtf',
    'warrant' => 'featuresStocksCommonStockTypeWarrant',
    _ => 'featuresStocksCommonStockTypeStock',
  });

  /// 由大到小，照順序給顏色。
  List<ApSegment> _items(ApPalette p) {
    final sums = <String, (String, num)>{};
    for (final s in widget.held) {
      final value = s.valueTwd;
      if (value == null) continue;
      final (id, name) = switch (_by) {
        _By.stock => (s.id, s.name),
        _By.market => (s.market, _market(s.market)),
        _By.type => (s.type, _type(s.type)),
      };
      sums[id] = (name, (sums[id]?.$2 ?? 0) + value);
    }
    final rows = sums.entries.toList()
      ..sort((a, b) => b.value.$2.compareTo(a.value.$2));
    return [
      for (final (index, row) in rows.indexed)
        ApSegment(
          id: row.key,
          name: row.value.$1,
          value: row.value.$2,
          color: p.categories[index % p.categories.length],
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => ApCard(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ApCardHeader(
          title: trKey('uiInvestSplitTitle'),
          padding: const EdgeInsets.only(top: 8),
        ),
        ApSegmented<_By>(
          options: [
            (_By.stock, trKey('uiInvestSplitStock')),
            (_By.market, trKey('uiInvestSplitMarket')),
            (_By.type, trKey('uiInvestSplitType')),
          ],
          value: _by,
          onChanged: (by) => setState(() => _by = by),
        ),
        const SizedBox(height: 12),
        ValueListenableBuilder(
          valueListenable: amountsHidden,
          builder: (context, hidden, _) => ApSegments(
            items: _items(context.ap),
            hidden: hidden,
            showShare: true,
            otherName: _by == _By.stock
                ? (count) => trKey('uiInvestSplitOthers', {'count': count})
                : null,
            // 合併起來的那幾檔沒有自己的頁面，上面的清單就看得到。
            opensOthers: false,
            onSelect: _by != _By.stock
                ? null
                : (segment) => widget.onOpen(
                    widget.held.firstWhere((s) => s.id == segment.id),
                  ),
          ),
        ),
      ],
    ),
  );
}
