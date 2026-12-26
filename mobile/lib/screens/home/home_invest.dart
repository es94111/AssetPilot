import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../stocks/invest_models.dart';
import 'home_actions.dart';
import 'home_cards.dart';
import 'home_controller.dart';

/// 投資：市值、帳面損益和最大的三檔，算法和投資頁相同。沒有股價或匯率的不算
/// 進去，另外寫清楚。
class HomeInvestCard extends StatelessWidget {
  const HomeInvestCard({
    super.key,
    required this.readOnly,
    required this.section,
    required this.onRetry,
    required this.actions,
  });

  static const _shown = 3;

  /// 檢視者不能新增。
  final bool readOnly;
  final HomeSection<Portfolio> section;
  final VoidCallback onRetry;
  final HomeActions actions;

  @override
  Widget build(BuildContext context) {
    final data = section.data;
    return ApCard(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ApCardHeader(
            padding: homeHeaderPadding,
            title: trKey('uiAppInvest'),
            link: trKey('uiAppHomeHoldings'),
            onLink: actions.openStocks,
          ),
          if (data == null)
            section.failed
                ? HomeSectionFailed(onRetry: onRetry)
                : const HomeLoadingLines()
          else if (data.held.isEmpty)
            HomeEmptyLine(
              trKey('uiHomeInvestEmpty'),
              action: readOnly ? null : trKey('uiHomeInvestAdd'),
              onAction: actions.openStocks,
            )
          else
            ..._holdings(context, data),
        ],
      ),
    );
  }

  List<Widget> _holdings(BuildContext context, Portfolio data) {
    final p = context.ap;
    final counted = [
      for (final stock in data.held)
        if (stock.valueTwd != null) stock,
    ]..sort((a, b) => b.valueTwd!.compareTo(a.valueTwd!));
    final left = data.held.length - counted.length;
    final top = counted.take(_shown).toList();
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (data.value case final value?)
              ApMoney.hero(value, style: ApType.amountMid)
            else
              const Text('—', style: ApType.amountMid),
            if (data.profit case final profit?)
              MergeSemantics(
                child: Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      trKey('uiAppHomeBookProfit'),
                      style: ApType.body.copyWith(color: p.text2),
                    ),
                    ApChange(
                      amount: profit,
                      percent: data.profitRate,
                      style: ApType.body,
                    ),
                  ],
                ),
              ),
            if (left > 0)
              Text(
                trKey('uiHomeNetWorthUnpriced', {'count': left}),
                style: ApType.sub.copyWith(color: p.warn),
              ),
          ],
        ),
      ),
      for (final (index, stock) in top.indexed) ...[
        if (index > 0)
          Divider(height: 1, color: p.line, indent: 16, endIndent: 16),
        ApRow(
          title: stock.name,
          subtitle: stock.symbol,
          amount: ApMoney(stock.valueTwd!),
          note: stock.returnRate == null
              ? null
              : ApChange(percent: stock.returnRate),
        ),
      ],
    ];
  }
}
