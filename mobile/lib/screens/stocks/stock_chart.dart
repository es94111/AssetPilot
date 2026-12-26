import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../ledger_clock.dart';
import '../../ui/charts/charts.dart';
import '../../ui/ui.dart';
import 'invest_models.dart';
import 'invest_text.dart';

enum ChartRange { m1, m3, m6, ytd, y1, all }

typedef _Points = ({List<DateTime> dates, List<num?> closes});

/// 股價走勢：成本線、買賣點、期間切換。按住可以讀每一天的數值。
class StockChart extends StatefulWidget {
  const StockChart({super.key, required this.stock, required this.trades});

  final Holding stock;
  final List<StockTrade> trades;

  @override
  State<StockChart> createState() => _StockChartState();
}

class _StockChartState extends State<StockChart> {
  /// 看下一檔時沿用剛才選的期間。
  static ChartRange _last = ChartRange.y1;

  final _loaded = <ChartRange, _Points>{};
  ChartRange _range = _last;
  Object? _error;
  bool _loading = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    if (!widget.stock.us) unawaited(_load());
  }

  /// 伺服器最多給五年。
  DateTime _from(DateTime today) {
    // 那個月沒有這一天時用月底。
    DateTime months(int count) {
      final last = DateTime(today.year, today.month - count + 1, 0);
      return today.day < last.day
          ? DateTime(last.year, last.month, today.day)
          : last;
    }

    final first = widget.trades.fold<DateTime?>(
      null,
      (first, t) => first == null || t.day.isBefore(first) ? t.day : first,
    );
    final oldest = DateTime(today.year - 5, today.month + 1);
    return switch (_range) {
      ChartRange.m1 => months(1),
      ChartRange.m3 => months(3),
      ChartRange.m6 => months(6),
      ChartRange.ytd => DateTime(today.year),
      ChartRange.y1 => months(12),
      // 從第一次買進的前一週開始，看得到買進前的價格。
      ChartRange.all => switch (first ?? today) {
        final day when daysBetween(oldest, day) < 7 => oldest,
        final day => DateTime(day.year, day.month, day.day - 7),
      },
    };
  }

  Future<void> _load() async {
    final request = ++_request;
    final range = _range;
    final today = LedgerClock.today();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final json = await ApiClient.instance.stockHistory(
        widget.stock.id,
        from: ymd(_from(today)),
        to: ymd(today),
      );
      final candles = [
        for (final c in jsonRows(json['candles'], (row) => row))
          if ((DateTime.tryParse(jsonText(c['date'])), jsonNumber(c['close']))
              case (final date?, final close?) when close > 0)
            (date, close),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      // 現價比最後一天新時補上去，圖和下面的現價才會一致。
      final (date, price) = (widget.stock.quoteDate, widget.stock.price);
      if (candles.isNotEmpty &&
          date != null &&
          price != null &&
          date.isAfter(candles.last.$1)) {
        candles.add((date, price));
      }
      _loaded[range] = (
        dates: [for (final (date, _) in candles) date],
        closes: [for (final (_, close) in candles) close],
      );
    } catch (error) {
      if (request == _request) _error = error;
    }
    if (!mounted || request != _request) return;
    setState(() => _loading = false);
  }

  void _pick(ChartRange range) {
    if (range == _range) return;
    unawaited(apHaptic(ApHaptic.switched));
    setState(() => _range = _last = range);
    if (_loaded[range] == null) {
      unawaited(_load());
    } else {
      _request++;
      setState(() {
        _loading = false;
        _error = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.stock.us) {
      return ApCard(
        child: InvestNote(investText('ChartTwOnly'), icon: ApIcons.chartLine),
      );
    }
    final points = _loaded[_range];
    final stock = widget.stock;
    final dates = points?.dates ?? const <DateTime>[];
    return ApCard(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ApLine(
            dates: dates,
            series: [
              ApLineSeries(
                name: stock.name,
                values: points?.closes ?? const [],
              ),
            ],
            style: ApNumberStyle.price,
            heading: investText('Chart'),
            summary: points == null ? null : _summary(points),
            // 股價是公開的；成本線與股數是自己的，隱藏金額時不畫。
            rule: stock.held && stock.avgCost > 0 && !amountsHidden.value
                ? ApLineRule(value: stock.avgCost, label: investText('MyCost'))
                : null,
            marks: amountsHidden.value ? const [] : _marks(dates),
            state: _loading
                ? const ApChartState.loading()
                : _error != null
                ? ApChartState.failed(
                    message: investText('ChartFailed'),
                    onRetry: _load,
                  )
                : const ApChartState.ready(),
            emptyText: investText('ChartEmpty'),
            height: 200,
          ),
          const SizedBox(height: 4),
          RangePicker(
            values: ChartRange.values,
            name: rangeName,
            value: _range,
            onChanged: _pick,
          ),
        ],
      ),
    );
  }

  /// `6 個月 ▲12.30%` 用文字寫，圖的結論只收文字。
  String? _summary(_Points points) {
    final closes = points.closes.nonNulls.toList();
    if (closes.length < 2 || closes.first <= 0) return null;
    final percent = (closes.last / closes.first - 1) * 100;
    final text = formatPercent(percent);
    return investText(
      text == formatPercent(0)
          ? 'RangeFlat'
          : percent > 0
          ? 'RangeUp'
          : 'RangeDown',
      {'range': _span(_range), 'percent': text},
    );
  }

  /// 同一天買賣好幾次時合成一個點，價格是平均。
  List<ApLineMark> _marks(List<DateTime> dates) {
    if (dates.isEmpty) return const [];
    final days = {for (final (i, d) in dates.indexed) ymd(d): i};
    final groups = <(int, bool), List<StockTrade>>{};
    for (final t in widget.trades) {
      final index = days[t.date];
      if (index == null || t.price <= 0) continue;
      (groups[(index, t.sell)] ??= []).add(t);
    }
    return [
      for (final MapEntry(key: (index, sell), value: list) in groups.entries)
        ApLineMark(
          index: index,
          kind: sell ? ApLineMarkKind.sell : ApLineMarkKind.buy,
          value: list.length == 1
              ? list.single.price
              : list.fold<num>(0, (sum, t) => sum + t.price * t.shares) /
                    list.fold<num>(0, (sum, t) => sum + t.shares),
          count: list.fold<num>(0, (sum, t) => sum + t.shares),
        ),
    ];
  }
}

/// 句子裡的期間：「近 6 個月」，單獨寫「6月」會看成六月。
String _span(ChartRange range) => investText(switch (range) {
  ChartRange.m1 => 'Span1m',
  ChartRange.m3 => 'Span3m',
  ChartRange.m6 => 'Span6m',
  ChartRange.ytd => 'RangeYtd',
  ChartRange.y1 => 'Span1y',
  ChartRange.all => 'SpanAll',
});

String rangeName(ChartRange range) => investText(switch (range) {
  ChartRange.m1 => 'Range1m',
  ChartRange.m3 => 'Range3m',
  ChartRange.m6 => 'Range6m',
  ChartRange.ytd => 'RangeYtd',
  ChartRange.y1 => 'Range1y',
  ChartRange.all => 'RangeAll',
});

/// 期間切換。六、七個選項一排，字放大時換行。
class RangePicker<T> extends StatelessWidget {
  const RangePicker({
    super.key,
    required this.values,
    required this.name,
    required this.value,
    required this.onChanged,
  });

  final List<T> values;
  final String Function(T range) name;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    Widget option(T range) {
      final selected = range == value;
      return Semantics(
        button: true,
        inMutuallyExclusiveGroup: true,
        selected: selected,
        child: InkWell(
          onTap: () => onChanged(range),
          borderRadius: BorderRadius.circular(ApCorner.control),
          child: Container(
            constraints: const BoxConstraints(
              minHeight: ApLayout.touch,
              minWidth: 44,
            ),
            alignment: Alignment.center,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: selected ? p.accentSoft : null,
                borderRadius: BorderRadius.circular(ApCorner.tag),
              ),
              child: Text(
                name(range),
                style: ApType.body.copyWith(
                  fontSize: 14,
                  height: 20 / 14,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? p.accentText : p.text2,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Semantics(
      label: investText('Range'),
      child: Material(
        type: MaterialType.transparency,
        child: MediaQuery.textScalerOf(context).scale(10) > 12
            ? Wrap(
                children: [
                  for (final range in values)
                    IntrinsicWidth(child: option(range)),
                ],
              )
            : Row(
                children: [
                  for (final range in values) Expanded(child: option(range)),
                ],
              ),
      ),
    );
  }
}
