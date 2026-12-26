import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../accounts/account_fields.dart' show currencyName;
import '../plan/plan_widgets.dart' show PlanPick;
import 'exact.dart';
import 'invest_models.dart';
import 'invest_text.dart';

/// 交易分頁的篩選：哪一檔、哪一段日期。空的就是全部。規則和網頁的
/// `shared/records.ts` 相同。
@immutable
class TradeFilter {
  const TradeFilter({this.stockId = '', this.from, this.to});

  final String stockId;
  final DateTime? from, to;

  bool get dated => from != null || to != null;
  bool get empty => stockId.isEmpty && !dated;

  bool matches(StockTrade trade) =>
      (stockId.isEmpty || trade.stockId == stockId) &&
      (from == null || !trade.day.isBefore(from!)) &&
      (to == null || !trade.day.isAfter(to!));

  TradeFilter stock(String id) => TradeFilter(stockId: id, from: from, to: to);
  TradeFilter dates(DateTime? from, DateTime? to) =>
      TradeFilter(stockId: stockId, from: from, to: to);

  /// 剛好是一整年時是那一年。
  int? get year => switch ((from, to)) {
    (final from?, final to?)
        when from == DateTime(from.year) && to == DateTime(from.year, 12, 31) =>
      from.year,
    _ => null,
  };

  /// `2026 年`、`12/1－12/24`、`12/1 以後`。
  String dateText(DateTime today) => switch ((year, from, to)) {
    (final year?, _, _) => trKey('uiInvestListYear', {'year': year}),
    (_, final from?, final to?) =>
      '${shortDay(from, today)}－${shortDay(to, today)}',
    (_, final from?, _) => trKey('uiInvestListSince', {
      'date': shortDay(from, today),
    }),
    (_, _, final to?) => trKey('uiInvestListUntil', {
      'date': shortDay(to, today),
    }),
    _ => trKey('uiInvestListDate'),
  };
}

/// 名稱或代號有這幾個字。
bool matchesStock(String query, String name, String symbol) {
  final words = query.trim().toLowerCase();
  return words.isEmpty ||
      name.toLowerCase().contains(words) ||
      symbol.toLowerCase().contains(words);
}

/// 「股票」「日期」兩個篩選，選過的可以直接按掉。
class TradeFilterChips extends StatelessWidget {
  const TradeFilterChips({
    super.key,
    required this.filter,
    required this.trades,
    required this.today,
    required this.onChanged,
  });

  final TradeFilter filter;
  final List<StockTrade> trades;
  final DateTime today;
  final ValueChanged<TradeFilter> onChanged;

  static String _name(StockTrade trade) =>
      trade.name.isEmpty ? trade.symbol : trade.name;

  Future<void> _pickStock(BuildContext context) async {
    // 有買賣過的才列，最近買賣的在前面。
    final stocks = <String, StockTrade>{};
    for (final trade in trades) {
      stocks.putIfAbsent(trade.stockId, () => trade);
    }
    final picked = await apPickOption<String>(
      context,
      title: trKey('uiInvestListStock'),
      value: filter.stockId,
      options: [
        ApOption('', trKey('uiAppStockAllStocks')),
        for (final MapEntry(key: id, value: trade) in stocks.entries)
          ApOption(id, _name(trade), detail: trade.symbol),
      ],
    );
    if (picked != null) onChanged(filter.stock(picked.value));
  }

  Future<void> _pickDates(BuildContext context) async {
    const all = 0, custom = -1;
    final picked = await apPickOption<int>(
      context,
      title: trKey('uiInvestListDate'),
      value: !filter.dated ? all : filter.year ?? custom,
      options: [
        ApOption(all, trKey('uiInvestListAllDates')),
        for (final year in [today.year, today.year - 1])
          ApOption(year, trKey('uiInvestListYear', {'year': year})),
        ApOption(
          custom,
          trKey('uiReportsPeriodCustom'),
          detail: trKey('uiAppReportsCustomHint'),
        ),
      ],
    );
    if (picked == null || !context.mounted) return;
    if (picked.value == all) return onChanged(filter.dates(null, null));
    if (picked.value != custom) {
      return onChanged(
        filter.dates(DateTime(picked.value), DateTime(picked.value, 12, 31)),
      );
    }
    final range = await apShowSheet<(DateTime?, DateTime?)>(
      context,
      title: trKey('uiReportsPeriodCustom'),
      builder: (_) => _DateRange(filter: filter, today: today),
    );
    if (range != null) onChanged(filter.dates(range.$1, range.$2));
  }

  @override
  Widget build(BuildContext context) {
    final chosen = trades.where((t) => t.stockId == filter.stockId).firstOrNull;
    return Wrap(
      spacing: 8,
      children: [
        ApChip(
          key: const ValueKey('trades-stock'),
          label: filter.stockId.isEmpty
              ? trKey('uiInvestListStock')
              : chosen == null
              ? trKey('uiInvestListUnknownStock')
              : _name(chosen),
          selected: filter.stockId.isNotEmpty,
          dropdown: true,
          onTap: () => unawaited(_pickStock(context)),
          onRemove: () => onChanged(filter.stock('')),
        ),
        ApChip(
          key: const ValueKey('trades-dates'),
          label: filter.dateText(today),
          selected: filter.dated,
          dropdown: true,
          onTap: () => unawaited(_pickDates(context)),
          onRemove: () => onChanged(filter.dates(null, null)),
        ),
      ],
    );
  }
}

/// 自己選的起訖日，只選一邊也可以。
class _DateRange extends StatefulWidget {
  const _DateRange({required this.filter, required this.today});

  final TradeFilter filter;
  final DateTime today;

  @override
  State<_DateRange> createState() => _DateRangeState();
}

class _DateRangeState extends State<_DateRange> {
  late DateTime? _from = widget.filter.from, _to = widget.filter.to;

  Future<void> _pick(DateTime? now, ValueChanged<DateTime> onPicked) async {
    final day = await apPickDate(
      context,
      initial: now ?? widget.today,
      today: widget.today,
    );
    if (day != null && mounted) setState(() => onPicked(day));
  }

  Widget _field(String label, DateTime? day, ValueChanged<DateTime> onPicked) =>
      PlanPick(
        label: label,
        value: day == null
            ? null
            : ApDateHeader.text(day, widget.today).split('\u3000').first,
        icon: ApIcons.calendarDays,
        error: _reversed && day == _to ? trKey('uiTxReversed') : null,
        onTap: () => unawaited(_pick(day, onPicked)),
      );

  bool get _reversed => _from != null && _to != null && _from!.isAfter(_to!);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(trKey('uiTxFrom'), _from, (day) => _from = day),
        const SizedBox(height: 16),
        _field(trKey('uiTxTo'), _to, (day) => _to = day),
        const SizedBox(height: 20),
        ApButton(
          label: trKey('uiAppReportsCustomDone'),
          large: true,
          onPressed: _reversed || (_from == null && _to == null)
              ? null
              : () => Navigator.pop(context, (_from, _to)),
        ),
      ],
    ),
  );
}

/// 一種幣別買了、賣了多少，付了多少費用與稅。
typedef TradeSum = ({String currency, num bought, num sold, num cost});

/// 不同幣別分開算，台幣排最前面。和網頁的 `sumTrades` 相同。
List<TradeSum> sumTrades(Iterable<StockTrade> trades) {
  final sums = <String, List<Exact>>{};
  for (final t in trades) {
    final sum = sums[t.currency] ??= [Exact.zero, Exact.zero, Exact.zero];
    sum[t.sell ? 1 : 0] += Exact.of(t.total);
    sum[2] += Exact.of(t.fee) + Exact.of(t.tax);
  }
  final order = sums.keys.toList()
    ..sort(
      (a, b) => a == 'TWD'
          ? -1
          : b == 'TWD'
          ? 1
          : a.compareTo(b),
    );
  return [
    for (final currency in order)
      (
        currency: currency,
        bought: sums[currency]![0].toNum(),
        sold: sums[currency]![1].toNum(),
        cost: sums[currency]![2].toNum(),
      ),
  ];
}

/// 目前條件一共買了、賣了多少。外幣把幣別寫在名稱裡，才不會看到兩個「買進」。
class TradeSums extends StatelessWidget {
  const TradeSums({
    super.key,
    required this.trades,
    required this.filtered,
    this.action,
  });

  final List<StockTrade> trades;
  final bool filtered;

  /// 筆數右邊的按鈕，例如「選取」。
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final quiet = ApType.sub.copyWith(color: p.text2);
    Widget part(String what, num amount, String currency) => MergeSemantics(
      // 字很大、金額又長時，金額換到下一行。
      child: Wrap(
        spacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            currency == 'TWD'
                ? what
                : trKey('uiAppStockInCurrency', {
                    'what': what,
                    // `美元 USD` 只要前面的名稱，金額已經寫 US$。
                    'currency': currencyName(currency).split(' ').first,
                  }),
            style: quiet,
          ),
          ApMoney(
            amount,
            currency: currency,
            style: ApType.body.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final sum in sumTrades(trades))
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Wrap(
              spacing: 16,
              runSpacing: 2,
              children: [
                if (sum.bought > 0)
                  part(trKey('uiAppStockBuy'), sum.bought, sum.currency),
                if (sum.sold > 0)
                  part(trKey('uiAppStockSell'), sum.sold, sum.currency),
                if (sum.cost > 0)
                  part(trKey('uiInvestTradesCost'), sum.cost, sum.currency),
              ],
            ),
          ),
        Row(
          children: [
            Expanded(
              child: Text(
                trKey(filtered ? 'uiInvestListFound' : 'uiInvestListTotal', {
                  'count': formatMoney(trades.length),
                }),
                style: quiet,
              ),
            ),
            ?action,
          ],
        ),
      ],
    );
  }
}
