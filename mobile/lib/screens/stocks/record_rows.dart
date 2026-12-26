import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import 'invest_models.dart';
import 'invest_text.dart';
import 'trade_selection.dart' show PickMark;

/// 買賣的一列。買賣不用紅綠，用文字分辨，顏色只留給賺賠。
class TradeRow extends StatelessWidget {
  const TradeRow({
    super.key,
    required this.trade,
    required this.today,
    this.named = true,
    this.dated = true,
    this.profit,
    this.picking = false,
    this.picked = false,
    this.onLongPress,
    required this.onTap,
  });

  final StockTrade trade;
  final DateTime today;

  /// 寫出是哪一檔，個股頁裡不用。
  final bool named;

  /// 寫日期，已經依日期分組時不用。
  final bool dated;

  /// 這次賣出賺賠多少，不知道時不寫。
  final num? profit;

  /// 正在多選，左邊有勾選圓。股利產生的不能選。
  final bool picking, picked;
  final VoidCallback? onLongPress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = trade;
    final what = investText(t.sell ? 'SoldShares' : 'BoughtShares', {
      'count': sharesText(t.shares),
    });
    final row = ApRow(
      leading: picking ? PickMark(on: picked, able: !t.fromDividend) : null,
      title: named ? (t.name.isEmpty ? t.symbol : t.name) : what,
      titleNote: named && t.name.isNotEmpty && t.name != t.symbol
          ? t.symbol
          : null,
      subtitle: [
        if (dated) shortDay(t.day, today),
        if (named) what,
        if (t.price > 0)
          investText('EachPrice', {
            'price': dealPriceText(t.price, t.currency),
          }),
        if (t.dayTrade) investText('DayTrade'),
        if (t.fromDividend) investText('FromDividend'),
      ].join('・'),
      amount: t.price == 0
          ? Text(investText('Free'))
          : ApMoney(t.total, currency: t.currency),
      note: profit == null
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${investText('ProfitTab')} '),
                Flexible(
                  child: ProfitMoney(
                    profit,
                    currency: t.currency,
                    style: ApType.sub,
                  ),
                ),
              ],
            ),
      onTap: onTap,
      onLongPress: onLongPress,
    );
    if (!picking) return row;
    return MergeSemantics(
      child: Semantics(
        selected: picked,
        child: ColoredBox(
          color: picked ? context.ap.accentSoft : context.ap.surface,
          child: row,
        ),
      ),
    );
  }
}

/// 股利的一列。還沒到發放日的寫「等入帳」。
class DividendRow extends StatelessWidget {
  const DividendRow({
    super.key,
    required this.dividend,
    required this.today,
    this.named = true,
    required this.onTap,
  });

  final StockDividend dividend;
  final DateTime today;
  final bool named;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = dividend;
    final gift = investText('PlusShares', {'count': sharesText(d.shares)});
    final kind = d.cash > 0 ? investText('Dividends') : gift;
    final waiting = d.day.isAfter(today);
    return ApRow(
      title: named ? (d.name.isEmpty ? d.symbol : d.name) : kind,
      subtitle: [
        shortDay(d.day, today),
        if (named) kind,
        if (d.cash > 0 && d.shares > 0) gift,
        if (d.reinvest)
          investText('Reinvested', {'count': sharesText(d.reinvestShares)}),
      ].join('・'),
      amount: d.cash > 0
          ? ApMoney(
              d.cash,
              currency: d.currency,
              sign: ApSign.always,
              color: waiting ? context.ap.text2 : context.ap.income,
            )
          : null,
      note: waiting ? Text(investText('Waiting')) : null,
      onTap: onTap,
    );
  }
}
