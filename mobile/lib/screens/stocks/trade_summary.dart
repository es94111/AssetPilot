import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import 'invest_text.dart';
import 'trade_form.dart';

/// 手續費與稅：台幣到元，外幣寫幣別。
String costText(num value, String currency) => currency == 'TWD'
    ? formatMoney(value)
    : '${currencyMark(currency)}${formatPrice(value)}';

/// 這一筆總共多少、剩幾股、大約賺賠多少。
class TradeSummary extends StatelessWidget {
  const TradeSummary({super.key, required this.form});

  final TradeForm form;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final total = form.total;
    if (form.amount == null) return const SizedBox(height: 4);
    final quiet = ApType.sub.copyWith(color: p.text2);
    final after = form.after;
    final outcome = form.outcome;
    final parts = [
      investText('AmountIs', {
        'amount': costText(form.amount!, form.currency),
      }),
      if (form.feeValue case final fee? when fee > 0)
        investText('FeeIs', {'amount': costText(fee, form.currency)}),
      if (form.taxValue case final tax? when tax > 0)
        investText('TaxIs', {'amount': costText(tax, form.currency)}),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: ApCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Semantics(
          container: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _line(
                investText(form.sell ? 'YouGet' : 'YouPay'),
                total == null
                    ? const MissingValue()
                    : Text(
                        costText(total, form.currency),
                        key: const ValueKey('trade-total'),
                      ),
              ),
              Text(parts.join(form.sell ? ' − ' : ' + '), style: quiet),
              if (outcome != null) ...[
                const SizedBox(height: 8),
                _line(
                  investText('AboutOutcome'),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ProfitMoney(outcome.profit, currency: form.currency),
                      if (outcome.rate != null)
                        Text(
                          formatPercent(outcome.rate!),
                          style: ApType.body.copyWith(
                            fontWeight: FontWeight.w600,
                            color: trendColor(context, outcome.profit),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (after != null) ...[
                const SizedBox(height: 4),
                Text(
                  form.tooMany
                      ? investText(
                          (form.sellable ?? 0) > 0
                              ? 'TooMany'
                              : 'NothingToSell',
                          {'count': sharesText(form.sellable ?? 0)},
                        )
                      : investText('AfterShares', {
                          'count': sharesText(after),
                        }),
                  style: form.tooMany
                      ? ApType.body.copyWith(
                          color: p.danger,
                          fontWeight: FontWeight.w600,
                        )
                      : quiet,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static Widget _line(String label, Widget value) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    children: [
      Text(label, style: ApType.body.copyWith(fontWeight: FontWeight.w500)),
      DefaultTextStyle.merge(style: ApType.amountMid, child: value),
    ],
  );
}

/// 表單最上面的「哪一檔」，新增時可以換。
class StockPickerLine extends StatelessWidget {
  const StockPickerLine({
    super.key,
    required this.name,
    required this.symbol,
    required this.onTap,
    this.wrong = false,
  });

  final String name, symbol;
  final VoidCallback? onTap;
  final bool wrong;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final empty = name.isEmpty && symbol.isEmpty;
    return Semantics(
      button: onTap != null,
      child: InkWell(
        key: const ValueKey('record-stock'),
        onTap: onTap,
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(ApCorner.control),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: ApLayout.touch),
          child: Row(
            children: [
              Flexible(
                child: Text.rich(
                  TextSpan(
                    text: empty ? investText('PickStock') : name,
                    children: [
                      TextSpan(
                        text: ' $symbol',
                        style: ApType.body.copyWith(color: p.text2),
                      ),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: ApType.row.copyWith(
                    fontWeight: FontWeight.w600,
                    color: wrong
                        ? p.danger
                        : empty
                        ? p.accentText
                        : p.text,
                  ),
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 4),
                Icon(ApIcons.chevronDown, size: 18, color: p.text2),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
