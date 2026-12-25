import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import 'invest_models.dart';
import 'invest_text.dart';
import 'portfolio_header.dart';

enum ReturnPart { profit, realized, dividend }

/// 總報酬的算式：帳面損益＋已賣出損益＋已領股利。選了一項就回傳，去看它的明細。
Future<ReturnPart?> showReturnSheet(
  BuildContext context,
  Portfolio portfolio,
) => apShowSheet<ReturnPart>(
  context,
  title: investText('TotalReturn'),
  builder: (context) => ReturnEquation(
    portfolio: portfolio,
    onPart: (part) => Navigator.pop(context, part),
  ),
);

/// 直式的算式，每一項下面說明是什麼。
class ReturnEquation extends StatelessWidget {
  const ReturnEquation({
    super.key,
    required this.portfolio,
    required this.onPart,
  });

  final Portfolio portfolio;
  final ValueChanged<ReturnPart> onPart;

  @override
  Widget build(BuildContext context) {
    final all = portfolio;
    final notes = [
      ...missingNotes(all),
      if (all.realized == null) investText('RealizedUnknown'),
      if (all.dividend == null) investText('DividendUnknown'),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (part, name, value) in [
            (ReturnPart.profit, 'Profit', all.profit),
            (ReturnPart.realized, 'Realized', all.realized),
            (ReturnPart.dividend, 'Dividend', all.dividend),
          ])
            ApRow(
              title: investText(name),
              subtitle: investText('${name}Hint'),
              // 三項不上色，只有結果看漲跌。
              amount: ProfitMoney(value, plain: true),
              chevron: true,
              onTap: () => onPart(part),
            ),
          _line(context),
          ApRow(
            title: investText('TotalReturn'),
            subtitle: investText('TotalReturnSum'),
            amount: ProfitMoney(all.totalReturn, style: ApType.title),
          ),
          _line(context),
          _small(context, 'CostAll', ApMoney(all.cost)),
          _small(
            context,
            'ProfitRate',
            all.profitRate == null
                ? const MissingValue()
                : ApChange(percent: all.profitRate, style: ApType.body),
          ),
          for (final note in notes)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: InvestNote(note, warn: true),
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _line(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Divider(height: 1, color: context.ap.lineStrong),
  );

  Widget _small(BuildContext context, String name, Widget value) =>
      MergeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(
                investText(name),
                style: ApType.body.copyWith(color: context.ap.text2),
              ),
              DefaultTextStyle.merge(style: ApType.amountRow, child: value),
            ],
          ),
        ),
      );
}
