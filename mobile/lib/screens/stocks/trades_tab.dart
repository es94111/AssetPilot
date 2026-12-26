import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'invest_actions.dart';
import 'invest_models.dart';
import 'invest_store.dart';
import 'invest_text.dart';
import 'record_rows.dart';
import 'section_slivers.dart';
import 'trade_filter.dart';
import 'trade_list.dart';

/// 全部的買賣，依月份分組，新的在前。長按一筆或按「選取」可以一次選好幾筆。
class TradesTab extends StatefulWidget {
  const TradesTab({
    super.key,
    required this.store,
    required this.list,
    required this.search,
    required this.onClear,
  });

  final InvestStore store;

  /// 目前的條件與選取，頁面的標題與底部也要用。
  final TradeList list;

  /// 搜尋框，跟著內容一起捲。
  final Widget search;

  /// 清掉搜尋的文字。
  final VoidCallback onClear;

  @override
  State<TradesTab> createState() => _TradesTabState();
}

class _TradesTabState extends State<TradesTab> {
  InvestStore get _store => widget.store;
  TradeList get _list => widget.list;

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

  void _pick(StockTrade trade) => trade.fromDividend
      ? apToast(
          context,
          investText('FromDividendHint'),
          kind: ApToastKind.plain,
        )
      : _list.toggle(trade);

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
    final rows = _list.rows;
    final months = groupByMonth(rows, (t) => t.day);
    final canPick = _list.canPick, picking = _list.picking;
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
              value: _list.sell,
              onChanged: _list.showSide,
            ),
            TradeFilterChips(
              filter: _list.filter,
              trades: all,
              today: _store.today,
              onChanged: _list.showOnly,
            ),
            if (rows.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 0, 0),
                child: TradeSums(
                  trades: rows,
                  filtered: _list.filtered,
                  // 正在多選時按鈕留在原位但不能按，清單才不會跳動。
                  action: canPick
                      ? ApButton.text(
                          label: trKey('uiTxSelect'),
                          onPressed: picking ? null : _list.start,
                        )
                      : null,
                ),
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
              _list.clear();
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
          row: (index) {
            final trade = trades[index];
            return TradeRow(
              key: ValueKey(trade.id),
              trade: trade,
              today: _store.today,
              picking: picking,
              picked: _list.has(trade),
              onLongPress: canPick ? () => _pick(trade) : null,
              onTap: () =>
                  picking ? _pick(trade) : openTrade(context, _store, trade),
            );
          },
        ),
      ],
    ];
  }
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
String monthText(DateTime month, DateTime today) => month.year == today.year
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
