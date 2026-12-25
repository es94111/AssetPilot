import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'invest_models.dart';
import 'invest_text.dart';

/// 個股最上面：我的帳面損益與報酬率。
class StockHeadline extends StatelessWidget {
  const StockHeadline({super.key, required this.stock, this.readOnly = false});

  final Holding stock;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final quiet = ApType.body.copyWith(color: context.ap.text2);
    if (!stock.held) return Text(investText('NotHeld'), style: quiet);
    final big = ApType.amountLarge.copyWith(fontSize: 40, height: 46 / 40);
    final (twd, own) = (stock.profitTwd, stock.profit);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          investText('MyProfit'),
          style: quiet.copyWith(fontWeight: FontWeight.w500),
        ),
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // 沒有匯率時寫原幣，不假裝成台幣。
            if (twd == null && own != null)
              ProfitMoney(own, currency: stock.currency, style: big, fit: true)
            else
              ProfitMoney(twd, style: big, fit: true),
            if (stock.returnRate != null)
              ApChange(
                percent: stock.returnRate,
                tag: true,
                style: ApType.body,
              ),
          ],
        ),
        if (stock.currency != 'TWD' && twd != null && own != null)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('${investText('AboutTwd')} · ', style: quiet),
              ProfitMoney(
                own,
                currency: stock.currency,
                style: quiet,
                plain: true,
              ),
            ],
          ),
        if (!stock.priced)
          InvestNote(
            investText(
              stock.delisted
                  ? 'NoPriceDelisted'
                  : readOnly
                  ? 'NoPriceReadOnly'
                  : 'NoPriceHint',
            ),
            warn: true,
          )
        else if (stock.fx == null)
          InvestNote(
            investText('NoRateHint', {'currency': stock.currency}),
            warn: true,
          ),
      ],
    );
  }
}

/// 每股漲跌：`+13 ▲0.90%`。
class PriceChange extends StatelessWidget {
  const PriceChange({super.key, required this.change, this.percent, this.day});

  final num change;
  final num? percent;

  /// 寫在後面，不上色。
  final String? day;

  @override
  Widget build(BuildContext context) {
    final price = formatPrice(change.abs());
    final (sign, mark) = switch (change) {
      > 0 => ('+', '▲'),
      < 0 => ('−', '▼'),
      _ => ('', ''),
    };
    final text = [
      price,
      if (percent != null) formatPercent(percent!),
    ].join('，');
    return Text.rich(
      TextSpan(
        text: [
          '$sign$price',
          if (percent != null) '$mark${formatPercent(percent!)}',
        ].join(' '),
        style: TextStyle(color: trendColor(context, change)),
        children: [
          if (day != null)
            TextSpan(
              text: '　$day',
              style: TextStyle(color: context.ap.text2),
            ),
        ],
      ),
      semanticsLabel: [
        switch (change) {
          > 0 => investText('UpSpoken', {'amount': text}),
          < 0 => investText('DownSpoken', {'amount': text}),
          _ => text,
        },
        ?day,
      ].join('，'),
    );
  }
}

/// 個股的各項數字，兩欄；字放大時一欄。欄位、順序和網頁相同。
class StockFigures extends StatelessWidget {
  const StockFigures({
    super.key,
    required this.stock,
    required this.today,
    required this.stale,
    required this.share,
    required this.rate,
    required this.sold,
  });

  final Holding stock;
  final DateTime today;

  /// 股價沒有更新時，停在哪一天。
  final DateTime? stale;

  /// 占全部股票的百分比。
  final double? share;

  /// 含股利報酬率，還不知道時是 null。
  final num? rate;

  /// 有賣過才寫已賣出損益。
  final bool sold;

  @override
  Widget build(BuildContext context) {
    final s = stock;
    final foreign = s.currency != 'TWD';
    final warn = TextStyle(color: context.ap.warn);
    final items = <_Figure>[
      if (s.held) ...[
        _Figure('ShareCount', Text(sharesText(s.shares))),
        _Figure(
          'AvgCost',
          amountsHidden.value
              ? const ApMoney(0)
              : Text(priceText(s.avgCost, s.currency)),
        ),
      ],
      _Figure(
        'Price',
        s.priced
            ? Text(priceText(s.price, s.currency))
            : Text(investText('NoPrice'), style: warn),
        note: _priceNote(warn),
      ),
      if (s.held)
        _Figure(
          'MarketValue',
          s.value == null
              ? const MissingValue()
              : ApMoney(s.value!, currency: s.currency, fit: true),
          note: !foreign || !s.priced
              ? null
              : s.valueTwd == null
              ? Text(investText('NoRate'), style: warn)
              : Wrap(
                  children: [
                    Text('${investText('AboutTwd')} '),
                    ApMoney(s.valueTwd!, style: ApType.sub),
                  ],
                ),
        ),
      if (s.held && !s.delisted && s.hasDayGain)
        _Figure(
          'DayGain',
          ProfitMoney(s.dayGain, fit: true),
          vars: {
            'day': s.quoteDate == null
                ? trKey('featuresCalendarToday')
                : quoteDay(s.quoteDate!, today),
          },
        ),
      if (sold)
        _Figure(
          'Realized',
          ProfitMoney(s.realizedTwd, fit: true),
          note: foreign
              ? ProfitMoney(
                  s.realized,
                  currency: s.currency,
                  style: ApType.sub,
                )
              : null,
        ),
      _Figure(
        'Dividend',
        s.dividendTwd == null
            ? const MissingValue()
            : ApMoney(s.dividendTwd!, fit: true),
        note: s.dividendMonths.isEmpty
            ? null
            : Text(
                investText('DividendMonths', {
                  'months': [
                    for (final month in s.dividendMonths)
                      investText('Month', {'month': month}),
                  ].join('、'),
                }),
              ),
      ),
      _Figure('TotalReturn', ProfitMoney(s.totalReturnTwd, fit: true)),
      _Figure(
        'DividendRate',
        rate == null
            ? const MissingValue()
            : ApChange(percent: rate, style: ApType.amountRow),
      ),
      if (s.held)
        _Figure(
          'ShareOfAll',
          share == null
              ? const MissingValue()
              : Text('${share!.toStringAsFixed(1)}%'),
        ),
    ];
    final single = MediaQuery.textScalerOf(context).scale(16) >= 22;
    return ApCard(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 兩個一排，同一排的說明有長有短時標籤仍然對齊。
          for (var i = 0; i < items.length; i += single ? 1 : 2)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: items[i]),
                if (!single) ...[
                  const SizedBox(width: 16),
                  Expanded(
                    child: i + 1 < items.length
                        ? items[i + 1]
                        : const SizedBox(),
                  ),
                ],
              ],
            ),
          if (s.net case final net?)
            if (s.held) _SellNow(stock: s, net: net),
          if (s.note.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                s.note.trim(),
                style: ApType.body.copyWith(color: context.ap.text2),
              ),
            ),
        ],
      ),
    );
  }

  Widget? _priceNote(TextStyle warn) {
    if (!stock.priced) return null;
    if (stale case final stale?) {
      return Text(
        investText('StalePrice', {'date': quoteDay(stale, today)}),
        style: stock.delisted ? null : warn,
      );
    }
    final (change, date) = (stock.dayChange, stock.quoteDate);
    if (change == null) return Text(investText('NoDay'));
    return PriceChange(
      change: change,
      percent: stock.dayPercent,
      day: date == null ? null : quoteDay(date, today),
    );
  }
}

/// 現在賣出大約拿回多少，扣了哪些費用。
class _SellNow extends StatelessWidget {
  const _SellNow({required this.stock, required this.net});

  final Holding stock;
  final num net;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final costs = ApType.sub.copyWith(color: p.text2);
    Widget money(num value) =>
        ApMoney(value, currency: stock.currency, style: costs, color: p.text2);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: p.surface2,
        borderRadius: BorderRadius.circular(ApCorner.control),
      ),
      child: MergeSemantics(
        child: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              investText('SellNet'),
              style: ApType.body.copyWith(color: p.text2),
            ),
            ApMoney(net, currency: stock.currency, style: ApType.amountRow),
            if (stock.sellFee + stock.sellTax > 0)
              Wrap(
                children: [
                  Text('${investText('NetFee')} ', style: costs),
                  money(stock.sellFee),
                  Text('${investText('NetTax')} ', style: costs),
                  money(stock.sellTax),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value, {this.note, this.vars = const {}});

  final String label;
  final Widget value;
  final Widget? note;
  final Map<String, Object> vars;

  @override
  Widget build(BuildContext context) {
    final quiet = ApType.sub.copyWith(color: context.ap.text2);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(investText(label, vars), style: quiet),
            DefaultTextStyle.merge(style: ApType.amountRow, child: value),
            if (note != null) DefaultTextStyle.merge(style: quiet, child: note!),
          ],
        ),
      ),
    );
  }
}
