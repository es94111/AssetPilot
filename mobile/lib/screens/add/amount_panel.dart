import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'add_form.dart';
import 'amount_expression.dart';
import 'detail_rows.dart';

/// 幣別、算式與大金額。固定在鍵盤和分類上方，不跟著捲動。
class AmountPanel extends StatelessWidget {
  const AmountPanel({
    super.key,
    required this.form,
    required this.tally,
    required this.compact,
    required this.rate,
    required this.onCurrency,
    required this.onRate,
  });

  final AddForm form;

  /// 連續記帳時的「已記 3 筆・540」。
  final String? tally;

  /// 矮螢幕。
  final bool compact;

  /// 系統匯率，不知道時是 null。
  final num? rate;
  final VoidCallback? onCurrency;
  final VoidCallback onRate;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final decimals = form.decimals;
    final number = form.amount.display(decimals);
    final (note, wrong) = _note();
    final currency = form.currency;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (tally != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        tally!,
                        style: ApType.sub.copyWith(
                          color: p.accentText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  // 有金額時幣別換了要看得出來，差很多。
                  Flash(
                    times: form.currencySwitches,
                    builder: (on) => onCurrency == null
                        ? _fixedCurrency(p, on)
                        : Semantics(
                            label: trKey('featuresCommonCurrency'),
                            child: ApChip(
                              key: const ValueKey('add-currency'),
                              label: currency.isEmpty
                                  ? trKey('featuresCommonCurrency')
                                  : currency,
                              icon: form.problem == AddProblem.currency
                                  ? ApIcons.circleAlert
                                  : null,
                              dropdown: true,
                              selected: on,
                              onTap: onCurrency,
                            ),
                          ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SizedBox(height: compact ? 0 : 8),
                    _NoteLine(text: note, wrong: wrong),
                    Semantics(
                      liveRegion: true,
                      label: trKey('uiAddAmountIs', {
                        'amount': number,
                        'currency': currency,
                      }),
                      child: ExcludeSemantics(
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.3,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: form.amountSelected
                                  ? p.accent.withValues(alpha: .16)
                                  : null,
                              borderRadius: BorderRadius.circular(ApCorner.tag),
                            ),
                            child: SizedBox(
                              height: compact ? 44 : 60,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerEnd,
                                child: Text(
                                  number,
                                  key: const ValueKey('add-amount'),
                                  maxLines: 1,
                                  style: ApType.heroMobile.copyWith(
                                    letterSpacing: -.8,
                                    color: form.amount.isEmpty
                                        ? p.text3
                                        : p.text,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (form.foreign) _rateLine(context),
          SizedBox(height: compact ? 0 : 8),
        ],
      ),
    );
  }

  /// 轉帳的幣別就是轉出帳戶的，不能單獨換。
  Widget _fixedCurrency(ApPalette p, bool on) => Container(
    key: const ValueKey('add-currency-fixed'),
    margin: const EdgeInsets.symmetric(vertical: 8),
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Text(
      form.currency,
      style: ApType.body.copyWith(
        color: on ? p.accentText : p.text2,
        fontWeight: on ? FontWeight.w700 : null,
      ),
    ),
  );

  /// 大金額上面那行小字：缺金額的提示、算式，或「1.2 萬」。
  (String, bool) _note() {
    final result = form.result;
    if (form.problem == AddProblem.amount) {
      return (
        switch (result.status) {
          AmountStatus.divideByZero => trKey('uiAddDivideByZero'),
          AmountStatus.tooBig => trKey('uiAddTooBig'),
          AmountStatus.notPositive => trKey('uiAddNotPositive'),
          _ => trKey('uiAddNeedAmount'),
        },
        true,
      );
    }
    if (form.amount.hasOperator) {
      return ('${form.amount.formula}${result.rounded ? ' ≈' : ''}', false);
    }
    // 多打一個零時看得出來。
    if (result.ok && result.value >= 10000) {
      return (formatShort(result.value), false);
    }
    return ('', false);
  }

  Widget _rateLine(BuildContext context) {
    final p = context.ap;
    final manual = num.tryParse(form.fxRate);
    final used = manual ?? rate;
    final wrong = form.problem == AddProblem.rate;
    final amount = form.result;
    final text = [
      if (used != null && amount.ok)
        trKey('uiAddAboutTwd', {'amount': formatMoney(amount.value * used)}),
      used == null
          ? trKey('uiAddSystemRate')
          : trKey(manual == null ? 'uiAddRate' : 'uiAddRateManual', {
              'rate': '$used',
            }),
      if (form.feeApplies)
        if (form.fxFee.isNotEmpty)
          trKey('uiAddFeeManual', {'amount': form.fxFee})
        else if ((form.account?.overseasFeeRate ?? 0) > 0)
          trKey('uiAddFeeRate', {'rate': form.account!.overseasFeeRate}),
    ].join('・');
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Semantics(
        button: true,
        child: InkWell(
          key: const ValueKey('add-rate'),
          onTap: onRate,
          borderRadius: BorderRadius.circular(ApCorner.control),
          child: Container(
            constraints: const BoxConstraints(minHeight: ApLayout.touch),
            padding: const EdgeInsetsDirectional.only(start: 12),
            alignment: AlignmentDirectional.centerEnd,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '$text '),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Icon(
                      ApIcons.pencil,
                      size: 14,
                      color: wrong ? p.danger : p.accentText,
                    ),
                  ),
                ],
              ),
              textAlign: TextAlign.end,
              style: ApType.sub.copyWith(color: wrong ? p.danger : p.text2),
            ),
          ),
        ),
      ),
    );
  }
}

/// 算式很長時左邊捲出去，永遠看得到最後打的數字。
class _NoteLine extends StatelessWidget {
  const _NoteLine({required this.text, required this.wrong});

  final String text;
  final bool wrong;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Semantics(
      liveRegion: wrong,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 22),
        child: wrong
            ? Text(
                text,
                textAlign: TextAlign.end,
                style: ApType.body.copyWith(
                  color: p.danger,
                  fontWeight: FontWeight.w600,
                ),
              )
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true,
                child: Text(
                  text,
                  key: const ValueKey('add-formula'),
                  maxLines: 1,
                  style: ApType.row.copyWith(color: p.text2, height: 22 / 16),
                ),
              ),
      ),
    );
  }
}
