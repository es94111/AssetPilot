import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'tx_actions.dart';
import 'tx_refs.dart';

/// 明細裡的一列：左邊名稱、右邊內容。[onTap] 有給時右邊有 ›。
class TxField extends StatelessWidget {
  const TxField({
    super.key,
    required this.label,
    required this.child,
    this.onTap,
    this.trailing,
  });

  TxField.text({
    super.key,
    required this.label,
    required String text,
    this.onTap,
    this.trailing,
  }) : child = Text(text);

  final String label;
  final Widget child;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final stacked = MediaQuery.textScalerOf(context).scale(16) >= 22;
    final name = Text(label, style: ApType.body.copyWith(color: p.text2));
    final value = DefaultTextStyle.merge(
      style: ApType.row.copyWith(color: p.text),
      child: child,
    );
    final row = Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [name, value],
                  )
                : Row(
                    children: [
                      SizedBox(width: 92, child: name),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: value,
                        ),
                      ),
                    ],
                  ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          if (onTap != null) ...[
            const SizedBox(width: 8),
            Icon(ApIcons.chevronRight, size: 18, color: p.text3),
          ],
        ],
      ),
    );
    if (onTap == null) {
      return trailing == null ? MergeSemantics(child: row) : row;
    }
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(onTap: onTap, child: row),
      ),
    );
  }
}

/// 「12/24 19:42」，不是今年才寫年份。
String txTimeLabel(DateTime time, DateTime today) {
  String two(int n) => n.toString().padLeft(2, '0');
  final year = time.year == today.year ? '' : '${time.year}/';
  return '$year${time.month}/${time.day} ${two(time.hour)}:${two(time.minute)}';
}

/// 刪除 AI 記的交易：整組移除，包含轉帳的另一邊與手續費。
Future<TxOutcome> txRestoreCreated(
  BuildContext context,
  Txn tx,
  TxRefs refs,
  Txn? linked,
) async {
  final confirmed = await apConfirm(
    context,
    title: trKey('uiAppTxAiDeleteTitle', {'name': refs.title(tx)}),
    message: '${trKey('uiAppTxAiDeleteHint')}\n${txDescribe(tx, linked, refs)}',
    confirmLabel: trKey('uiAppTxDeleteThis'),
    danger: true,
  );
  if (!confirmed || !context.mounted) return TxOutcome.none;
  return txSend(
    context,
    () => ApiClient.instance.restoreAiCreatedTransaction(tx.id),
    trKey('mobileLegacyDeleted'),
    removing: [tx],
  );
}

/// 把備註換回 AI 修改之前的內容，先讓使用者看到前後兩段文字。
Future<TxOutcome> txRestoreNote(BuildContext context, Txn tx) async {
  final api = ApiClient.instance;
  try {
    final snapshot = await api.getAiNoteSnapshot(tx.id);
    if (!context.mounted) return TxOutcome.none;
    String text(String key) {
      final value = '${snapshot[key] ?? ''}'.trim();
      return value.isEmpty ? trKey('uiAppTxEmptyNote') : value;
    }

    final confirmed = await apConfirm(
      context,
      title: trKey('featuresTransactionsRestoreNoteTitle'),
      message: [
        '${trKey('featuresTransactionsRestoreNoteCurrentLabel')}：'
            '${text('currentNote')}',
        '${trKey('featuresTransactionsRestoreNotePreviewLabel')}：'
            '${text('preAiNote')}',
        '',
        trKey('featuresTransactionsRestoreNoteConfirmMessage'),
      ].join('\n'),
      confirmLabel: trKey('featuresTransactionsRestoreNote'),
    );
    if (!confirmed) return TxOutcome.none;
    await api.restoreAiNote(tx.id, snapshot['updatedAt'] as num);
    if (context.mounted) apToast(context, trKey('uiAppTxNoteRestored'));
    return TxOutcome.changed;
  } catch (error) {
    if (context.mounted) {
      apToast(context, txErrorText(error), kind: ApToastKind.error);
    }
    return TxOutcome.none;
  }
}

/// 信用卡還款時，一次付的錢怎麼分給每張卡。
Future<void> txShowRepayment(BuildContext context, String id) async {
  final RepaymentSummary summary;
  try {
    summary = RepaymentSummary.fromJson(
      await ApiClient.instance.getRepaymentSummary(id),
    );
  } catch (error) {
    if (context.mounted) {
      apToast(context, txErrorText(error), kind: ApToastKind.error);
    }
    return;
  }
  if (!context.mounted) return;
  await apShowSheet<void>(
    context,
    title: trKey('featuresTransactionsRepaymentSummaryTitle'),
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (summary.stale)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Icon(ApIcons.triangleAlert, size: 18, color: context.ap.warn),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    trKey('featuresTransactionsRepaymentSummaryStale'),
                    style: ApType.body,
                  ),
                ),
              ],
            ),
          ),
        TxField.text(label: trKey('featuresCommonDate'), text: summary.date),
        TxField.text(
          label: trKey('featuresAccountsRepaymentPaymentAccount'),
          text: summary.fromAccountName,
        ),
        TxField(
          label: trKey('featuresTransactionsRepaymentSummaryTotal'),
          child: ApMoney(
            summary.totalAmount,
            currency: summary.fromAccountCurrency,
            symbol: true,
          ),
        ),
        const SizedBox(height: 8),
        for (final item in summary.allocations)
          ApRow(
            leading: const ApIconBadge(icon: ApIcons.creditCard),
            title: item.cardName,
            subtitle: trKey(switch (item.status) {
              'modified' =>
                'featuresTransactionsRepaymentSummaryStatusModified',
              'deleted' => 'featuresTransactionsRepaymentSummaryStatusDeleted',
              _ => 'featuresTransactionsRepaymentSummaryStatusIntact',
            }),
            // amount 是付款帳戶扣的錢，加起來等於上面的總額。外幣卡另外寫卡片還了多少。
            amount: ApMoney(item.amount, currency: summary.fromAccountCurrency),
            note: item.amountInCardCurrency == item.amount
                ? null
                : ApMoney(
                    item.amountInCardCurrency,
                    currency: item.cardCurrency,
                    style: ApType.sub.copyWith(color: context.ap.text2),
                  ),
          ),
      ],
    ),
  );
}
