import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../add/add_types.dart';
import '../add/amount_expression.dart';
import 'account_rules.dart';
import 'repay_form.dart';
import 'repay_plan.dart';

/// 字很大時，頁首只留標題，說明改到內容最後，才看得到要還的卡。
bool _largeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) >= 22;

class RepayTopBar extends StatelessWidget {
  const RepayTopBar({super.key});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 56),
    child: Row(
      children: [
        const SizedBox(width: 4),
        ApIconButton(
          icon: ApIcons.x,
          label: trKey('commonClose'),
          onPressed: () => Navigator.maybePop(context),
        ),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                namesRoute: true,
                child: Text(
                  trKey('featuresAccountsRepaymentTitle'),
                  style: ApType.section,
                ),
              ),
              if (!_largeText(context))
                Text(
                  trKey('uiAppAccOnlyRecord'),
                  style: ApType.sub.copyWith(color: context.ap.text2),
                ),
            ],
          ),
        ),
        const ApHideAmountsButton(),
        const SizedBox(width: 4),
      ],
    ),
  );
}

/// 「2 張一起還」或那張卡的名稱。
String targetName(RepayTarget target) => target.together
    ? trKey('uiAppAccTogether', {'count': target.cards.length})
    : target.cards.single.name;

/// 「目前欠款 12,450」
String owedWords(Account card) =>
    '${trKey('uiAppAccOwed')} ${moneyWords(card.owed, card.currency)}';

/// 目前欠款，和這次要還的金額。
class RepayAmount extends StatelessWidget {
  const RepayAmount({super.key, required this.form, required this.compact});

  final RepayForm form;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final debts = form.debts;
    final currency = form.payer?.currency ?? 'TWD';
    final label = ApType.sub.copyWith(color: p.text2);
    final (note, wrong) = _note(currency);
    final number = form.amount.display(form.decimals);
    final bill = form.bill;
    final all = ApChip(
      // 還沒讀到欠款時不寫數字。
      label: debts == null
          ? trKey('uiTxTypeAll')
          : trKey('uiAccountsRepayAll', {
              'amount': moneyWords(form.full, currency),
            }),
      selected: debts != null && form.total == form.full,
      onTap: debts == null ? null : () => form.fill(form.full),
    );
    final amounts = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          flex: 5,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(trKey('uiAppAccOwed'), style: label),
              if (debts == null)
                const SizedBox(height: 32)
              else
                ApMoney(
                  debts.total,
                  currency: currency,
                  style: ApType.amountMid.copyWith(color: p.text),
                  fit: true,
                ),
              if (bill == null) all,
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 6,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Semantics(
                liveRegion: wrong,
                child: Text(
                  note,
                  textAlign: TextAlign.end,
                  style: wrong
                      ? label.copyWith(
                          color: p.danger,
                          fontWeight: FontWeight.w600,
                        )
                      : label,
                ),
              ),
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
                        height: compact ? 48 : 60,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerEnd,
                          child: Text(
                            number,
                            key: const ValueKey('repay-amount'),
                            maxLines: 1,
                            style: ApType.heroMobile.copyWith(
                              letterSpacing: -.8,
                              color: form.amount.isEmpty ? p.text3 : p.text,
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
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
      child: bill == null
          ? amounts
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                amounts,
                Wrap(
                  spacing: 8,
                  children: [
                    all,
                    ApChip(
                      label: trKey('uiAppAccPayBill', {
                        'amount': moneyWords(bill, currency),
                      }),
                      selected: form.total == bill,
                      onTap: () => form.fill(bill),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  /// 大金額上面那行小字：缺什麼、算式，或「這次還」。
  (String, bool) _note(String currency) {
    final result = form.result;
    if (form.tooSmall) {
      return (
        trKey('uiAppAccTooSmall', {
          'amount': formatMoney(form.debts!.least, currency: currency),
        }),
        true,
      );
    }
    if (form.problem == AddProblem.amount) {
      return (
        trKey(switch (result.status) {
          AmountStatus.divideByZero => 'uiAddDivideByZero',
          AmountStatus.tooBig => 'uiAddTooBig',
          AmountStatus.notPositive => 'uiAddNotPositive',
          _ => 'uiAddNeedAmount',
        }),
        true,
      );
    }
    if (form.amount.hasOperator) {
      return ('${form.amount.formula}${result.rounded ? ' ≈' : ''}', false);
    }
    return (
      currency == 'TWD'
          ? trKey('uiAppAccThisTime')
          : trKey(
              form.decimals == 0 ? 'uiAppAccThisTimeIn' : 'uiAppAccThisTimeCur',
              {'currency': currency},
            ),
      false,
    );
  }
}

/// 從哪裡扣、哪一天，和每張卡還完剩多少。
class RepayContent extends StatelessWidget {
  const RepayContent({
    super.key,
    required this.form,
    required this.targets,
    required this.onTarget,
    required this.onPayer,
    required this.onDate,
  });

  final RepayForm form;

  /// 全部的還法：一起還，或只還其中一張。只有一種時不顯示。
  final List<RepayTarget> targets;
  final ValueChanged<RepayTarget> onTarget;

  /// 只有一個帳戶能扣時不用選。
  final VoidCallback? onPayer;
  final VoidCallback onDate;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final payer = form.payer!;
    final target = form.target!;
    final shares = form.shares;
    final left = form.payerLeft;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (targets.length > 1) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                trKey('uiAppAccWhich'),
                style: ApType.sub.copyWith(color: p.text2),
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final other in targets)
                  ApChip(
                    key: ValueKey('repay-target-${other.id}'),
                    label: targetName(other),
                    selected: other.id == target.id,
                    onTap: () => onTarget(other),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          if (form.debts == null)
            ApCard(padding: EdgeInsets.zero, child: ApSkeleton.rows(count: 2))
          else
            ApCard.rows(
              rows: [for (final share in shares) _share(share, payer)],
            ),
          if (target.together)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(
                trKey('uiAppAccSplitNote', {'bank': payer.name}),
                style: ApType.sub.copyWith(color: p.text2),
              ),
            ),
          const SizedBox(height: 12),
          ApCard.rows(
            rows: [
              ApRow(
                key: const ValueKey('repay-payer'),
                leading: AccountBadge(payer.category),
                title: payer.name,
                subtitle: trKey('uiAppAccPayFromHere'),
                amount: ApMoney(
                  left,
                  currency: payer.currency,
                  color: left < 0 ? p.warn : null,
                ),
                note: Text(
                  trKey(
                    form.total == 0
                        ? 'uiAppAccPayerNow'
                        : left < 0
                        ? 'uiAppAccPayerShort'
                        : 'uiAppAccPayerLeft',
                  ),
                  style: TextStyle(color: left < 0 ? p.warn : null),
                ),
                chevron: onPayer != null,
                onTap: onPayer,
              ),
              ApRow(
                key: const ValueKey('repay-date'),
                leading: const ApIconBadge(icon: ApIcons.calendarDays),
                title: form.isToday
                    ? trKey('uiAppAccToday', {'date': monthDay(form.date)})
                    : '${form.date.year}/${monthDay(form.date)}',
                subtitle: trKey('uiAppAccRepayDate'),
                chevron: true,
                onTap: onDate,
              ),
            ],
          ),
          if (_largeText(context))
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(
                trKey('uiAppAccOnlyRecord'),
                style: ApType.sub.copyWith(color: p.text2),
              ),
            ),
        ],
      ),
    );
  }

  Widget _share(RepayShare share, Account payer) {
    final typed = share.amount > 0;
    return ApRow(
      leading: const AccountBadge('credit_card'),
      title: share.name,
      subtitle: typed ? shareWords(share, payer.currency) : null,
      amount: ApMoney(share.left.abs(), currency: share.currency),
      note: Text(
        trKey(
          !typed
              ? 'uiAppAccOwed'
              : share.left < 0
              ? 'uiAppAccWillPrepay'
              : share.left == 0
              ? 'uiAppAccWillClear'
              : 'uiAppAccWillOwe',
        ),
      ),
    );
  }
}

/// 「還 1,600」；卡片是外幣時兩邊都寫：「還 US$50.00（1,600）」。
String shareWords(RepayShare share, String payerCurrency) {
  final paid = moneyWords(share.amount, payerCurrency);
  if (share.currency == payerCurrency) {
    return trKey('uiAppAccPays', {'amount': paid});
  }
  return trKey('uiAppAccPaysBoth', {
    'amount': moneyWords(share.cardAmount, share.currency),
    'from': paid,
  });
}

/// 現在不能記還款：沒有帳戶能還這張卡，或都還清了。
class RepayBlocked extends StatelessWidget {
  const RepayBlocked({
    super.key,
    required this.card,
    required this.cleared,
    required this.canLink,
    required this.onLink,
    required this.onOther,
  });

  /// 找不到帳戶可以還的卡；null 是沒有欠款。
  final Account? card;

  /// 正要存的時候才發現已經還清了。
  final String? cleared;

  /// 有銀行帳戶，可以設定成扣款帳戶。
  final bool canLink;
  final ValueChanged<Account> onLink;

  /// 還有其他要還的卡。
  final VoidCallback? onOther;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final card = this.card;
    final hint = card == null
        ? cleared ?? trKey('uiAppAccAllPaidHint')
        : trKey(canLink ? 'uiAppAccNoPayerLink' : 'uiAppAccNoPayerAdd', {
            'currency': card.currency,
          });
    return ApScaffold(
      title: trKey('featuresAccountsRepaymentTitle'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trKey(card == null ? 'uiAppAccAllPaid' : 'uiAppAccNoPayer'),
                  style: ApType.section,
                ),
                const SizedBox(height: 6),
                Text(hint, style: ApType.body.copyWith(color: p.text2)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (card != null)
            ApCard.rows(
              rows: [
                ApRow(
                  leading: const AccountBadge('credit_card'),
                  title: card.name,
                  subtitle: canLink ? trKey('uiAppAccLinkThis') : null,
                  amount: ApMoney(card.owed, currency: card.currency),
                  note: Text(trKey('uiAppAccOwed')),
                  chevron: canLink,
                  onTap: canLink ? () => onLink(card) : null,
                ),
              ],
            ),
          if (onOther != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ApButton.text(
                label: trKey('uiAppAccOtherCard'),
                onPressed: onOther,
              ),
            ),
        ],
      ),
    );
  }
}
