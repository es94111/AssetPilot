import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import 'invest_models.dart';
import 'invest_text.dart';

/// 總市值、今天漲跌、總報酬。
class PortfolioHeader extends StatelessWidget {
  const PortfolioHeader({
    super.key,
    required this.portfolio,
    required this.today,
    required this.asking,
    required this.onReturn,
    required this.refresh,
  });

  final Portfolio portfolio;
  final DateTime today;

  /// 伺服器還在查今天的漲跌。這時的合計只有一部分，先不寫。
  final bool asking;

  /// 打開總報酬的算式。
  final VoidCallback onReturn;

  /// 右邊的「更新股價」，不能更新時是 null。
  final Widget? refresh;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final notes = [
      if (!asking && portfolio.dayChange != null && !portfolio.dayComplete)
        portfolio.dayUnknown > 0
            ? investText('DayPartial', {'count': portfolio.dayUnknown})
            : investText('DayPartialUnknown'),
      ...missingNotes(portfolio),
    ];
    final hero = ApType.heroMobile.copyWith(fontSize: 44, height: 50 / 44);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          investText('TotalValue'),
          style: ApType.body.copyWith(
            fontWeight: FontWeight.w500,
            color: p.text2,
          ),
        ),
        if (portfolio.value case final value?)
          ApMoney.hero(value, style: hero, live: true)
        else
          MissingValue(style: hero),
        const SizedBox(height: 4),
        if (portfolio.held.isNotEmpty)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [_day(context), ?refresh],
          ),
        for (final note in notes) InvestNote(note, warn: true),
        const SizedBox(height: 14),
        _TotalReturn(portfolio: portfolio, onTap: onReturn),
      ],
    );
  }

  Widget _day(BuildContext context) {
    final p = context.ap;
    final quiet = ApType.body.copyWith(color: p.text2);
    if (asking) return Text(investText('DayPending'), style: quiet);
    final (change, date) = (portfolio.dayChange, portfolio.dayDate);
    if (change == null) return Text(investText('NoDayChange'), style: quiet);
    return Wrap(
      spacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ApChange(
          amount: change,
          percent: portfolio.dayPercent,
          style: ApType.body,
        ),
        if (date != null) Text(quoteDay(date, today), style: quiet),
      ],
    );
  }
}

/// 沒有算進合計的持股，寫清楚是為什麼。
List<String> missingNotes(Portfolio portfolio) => [
  if (portfolio.unpriced > 0)
    investText('UnpricedNote', {'count': portfolio.unpriced}),
  if (portfolio.unrated > 0)
    investText('MissingRateNote', {'count': portfolio.unrated}),
];

class _TotalReturn extends StatelessWidget {
  const _TotalReturn({required this.portfolio, required this.onTap});

  final Portfolio portfolio;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ApCard.rows(
    rows: [
      ApRow(
        title: investText('TotalReturn'),
        subtitle: investText('TotalReturnParts'),
        amount: ProfitMoney(
          portfolio.totalReturn,
          style: ApType.title.copyWith(fontSize: 20, height: 28 / 20),
        ),
        chevron: true,
        onTap: onTap,
      ),
    ],
  );
}
