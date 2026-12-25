import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'invest_actions.dart';
import 'invest_store.dart';
import 'invest_text.dart';
import 'record_rows.dart';
import 'section_slivers.dart';
import 'trade_filter.dart';

/// 全部的買賣，依月份分組，新的在前。
class TradesTab extends StatefulWidget {
  const TradesTab({
    super.key,
    required this.store,
    required this.query,
    required this.search,
    required this.onClear,
  });

  final InvestStore store;
  final String query;

  /// 搜尋框，跟著內容一起捲。
  final Widget search;

  /// 清掉搜尋的文字。
  final VoidCallback onClear;

  @override
  State<TradesTab> createState() => _TradesTabState();
}

class _TradesTabState extends State<TradesTab> {
  /// null 是全部。
  bool? _sell;
  TradeFilter _filter = const TradeFilter();

  InvestStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _store.need([_store.trades]);
  }

  @override
  Widget build(BuildContext context) => InvestTabView(
    key: const ValueKey('invest-trades'),
    store: _store,
    sections: [_store.trades],
    slivers: _content,
  );

  List<Widget> _content(BuildContext context) {
    final all = _store.trades.data!;
    if (all.isEmpty) {
      final able = !_store.readOnly;
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ApEmptyState(
            title: investText('NoTrades'),
            message: able ? investText('NoTradesHint') : null,
            actionLabel: able ? investText('RecordBuy') : null,
            onAction: () => recordTrade(context, _store),
          ),
        ),
      ];
    }
    final rows = [
      for (final t in all)
        if ((_sell == null || t.sell == _sell) &&
            _filter.matches(t) &&
            matchesStock(widget.query, t.name, t.symbol))
          t,
    ];
    final months = groupByMonth(rows, (t) => t.day);
    final filtered =
        _sell != null || !_filter.empty || widget.query.trim().isNotEmpty;
    return [
      SliverToBoxAdapter(child: widget.search),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        sliver: SliverList.list(
          children: [
            ApSegmented<bool?>(
              options: [
                (null, investText('All')),
                (false, investText('Buy')),
                (true, investText('Sell')),
              ],
              value: _sell,
              onChanged: (sell) => setState(() => _sell = sell),
            ),
            TradeFilterChips(
              filter: _filter,
              trades: all,
              today: _store.today,
              onChanged: (filter) => setState(() => _filter = filter),
            ),
            if (rows.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: TradeSums(trades: rows, filtered: filtered),
              ),
          ],
        ),
      ),
      if (rows.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: ApEmptyState(
            title: trKey('uiInvestListNoMatch'),
            actionLabel: trKey('uiInvestListClear'),
            onAction: () {
              setState(() {
                _sell = null;
                _filter = const TradeFilter();
              });
              widget.onClear();
            },
          ),
        ),
      for (final (month, trades) in months) ...[
        SliverToBoxAdapter(
          child: SectionHeading(
            monthText(month, _store.today),
            trailing: [CountText(trades.length)],
          ),
        ),
        CardListSliver(
          count: trades.length,
          row: (index) => TradeRow(
            key: ValueKey(trades[index].id),
            trade: trades[index],
            today: _store.today,
            onTap: () => openTrade(context, _store, trades[index]),
          ),
        ),
      ],
    ];
  }
}

bool matchesStock(String query, String name, String symbol) {
  final words = query.trim().toLowerCase();
  return words.isEmpty ||
      name.toLowerCase().contains(words) ||
      symbol.toLowerCase().contains(words);
}

/// 依月份分組，月份與裡面的先後都照原本的順序。
List<(DateTime, List<T>)> groupByMonth<T>(
  Iterable<T> rows,
  DateTime Function(T row) dayOf,
) {
  final months = <DateTime, List<T>>{};
  for (final row in rows) {
    final day = dayOf(row);
    (months[DateTime(day.year, day.month)] ??= []).add(row);
  }
  return [for (final MapEntry(:key, :value) in months.entries) (key, value)];
}

/// `12 月`，不是今年再加年份。
String monthText(DateTime month, DateTime today) =>
    month.year == today.year
    ? investText('Month', {'month': month.month})
    : investText('YearMonth', {'year': month.year, 'month': month.month});

/// 標題右邊的「3 筆」。
class CountText extends StatelessWidget {
  const CountText(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Text(
      investText('CountRecords', {'count': count}),
      style: ApType.sub.copyWith(color: context.ap.text2),
    ),
  );
}
