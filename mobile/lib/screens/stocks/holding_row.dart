import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import 'holdings_view.dart';
import 'invest_models.dart';
import 'invest_text.dart';

/// 持股的一列：名稱、代號與股數，右邊是台幣市值與賺賠，或現價與今天漲跌。
class HoldingRow extends StatelessWidget {
  const HoldingRow({
    super.key,
    required this.stock,
    required this.today,
    this.stale,
    this.day,
    required this.figure,
    this.selected = false,
    required this.onTap,
  });

  final Holding stock;
  final DateTime today;
  /// 股價沒有更新時，停在哪一天。
  final DateTime? stale;

  /// 頁首的漲跌是哪一天的。這一檔不是同一天時要寫出來。
  final DateTime? day;
  final HoldingFigure figure;

  /// 平板右邊正在看這一檔。
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final row = ApRow(
      title: stock.name,
      subtitle: [
        '${stock.symbol} · '
            '${investText('Shares', {'count': sharesText(stock.shares)})}',
        if (stock.delisted) investText('Delisted'),
        if (!stock.delisted)
          if (stale case final stale?)
            investText('StalePrice', {'date': quoteDay(stale, today)})
          else if (figure == HoldingFigure.day &&
              stock.dayPercent != null &&
              stock.quoteDate != null &&
              day != null &&
              stock.quoteDate != day)
            quoteDay(stock.quoteDate!, today),
      ].join('・'),
      amount: _value(context),
      note: _note(context),
      onTap: onTap,
    );
    return Semantics(
      selected: selected ? true : null,
      child: selected
          ? ColoredBox(color: context.ap.accentSoft, child: row)
          : row,
    );
  }

  Widget _value(BuildContext context) {
    if (figure == HoldingFigure.day && stock.priced) {
      final price = priceText(stock.price, stock.currency);
      return Text(price, semanticsLabel: investText('PriceIs', {'price': price}));
    }
    if (stock.valueTwd case final value?) return ApMoney(value);
    if (!stock.priced) return const MissingValue();
    return Text(
      investText('NoRate'),
      style: ApType.sub.copyWith(color: context.ap.warn),
    );
  }

  Widget _note(BuildContext context) {
    if (!stock.priced) {
      return Text(
        investText('NoPrice'),
        style: TextStyle(color: context.ap.warn),
      );
    }
    // 沒有匯率時寫原幣，不假裝成台幣。
    final own = stock.fx == null;
    if (figure == HoldingFigure.day) return _day();
    final profit = own ? stock.profit : stock.profitTwd;
    if (profit == null) return const MissingValue();
    return ProfitColumns(
      amount: profit,
      percent: stock.returnRate,
      currency: own ? stock.currency : 'TWD',
    );
  }

  Widget _day() {
    final (gain, percent) = (stock.dayGain, stock.dayPercent);
    if (percent == null) return Text(investText('NoDay'));
    if (gain == null) {
      return ApChange(percent: percent, style: ProfitColumns.style);
    }
    // 今天才買進的，賺賠可能和股價漲跌相反，這時只寫賺賠。
    final opposite = gain.sign * percent.sign < 0;
    return ProfitColumns(amount: gain, percent: opposite ? null : percent);
  }
}

/// 已經賣光的一檔：右邊寫它一共賺賠多少。
class SoldRow extends StatelessWidget {
  const SoldRow({
    super.key,
    required this.stock,
    this.selected = false,
    required this.onTap,
  });

  final Holding stock;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final traded = stock.realized != 0 || stock.dividend != 0;
    final row = ApRow(
      title: stock.name,
      subtitle: [
        stock.symbol,
        if (stock.delisted) investText('Delisted'),
      ].join('・'),
      amount: traded
          ? ProfitMoney(
              stock.realizedTwd ?? stock.realized,
              currency: stock.realizedTwd == null ? stock.currency : 'TWD',
            )
          : null,
      note: Text(investText(traded ? 'Realized' : 'NeverHeld')),
      onTap: onTap,
    );
    return selected
        ? ColoredBox(color: context.ap.accentSoft, child: row)
        : row;
  }
}
