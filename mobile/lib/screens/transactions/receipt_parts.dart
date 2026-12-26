import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../invoices/invoice_models.dart' show invoiceNumberText;
import 'tx_paper.dart';

/// 收據的抬頭：「發票」與號碼，[detail] 是下面的小字。交易明細和發票頁共用。
class ReceiptHeader extends StatelessWidget {
  const ReceiptHeader({super.key, required this.number, this.detail});

  final String number;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              header: true,
              child: Text(
                trKey('featuresInvoicesTitle'),
                style: ApType.section,
              ),
            ),
            Text(
              invoiceNumberText(number),
              style: ApType.body.copyWith(color: p.text2),
            ),
          ],
        ),
        if (detail case final detail?)
          Text(detail, style: ApType.sub.copyWith(color: p.text3)),
      ],
    );
  }
}

/// 收據的一個品項。[below] 放在名稱下面，例如分類。
class ReceiptLine extends StatelessWidget {
  const ReceiptLine(this.item, {super.key, this.below = const []});

  final InvoiceLine item;
  final List<Widget> below;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final small = ApType.sub.copyWith(color: p.text3);
    final quantity = num.tryParse(item.quantity ?? '') ?? 1;
    // 折抵後實付和原價不同時，兩個都寫。
    final paid = item.netAmount ?? item.subtotal;
    Widget note(String label, num? amount) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Text(label, style: small),
        TxPrice(amount, style: small),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name, style: ApType.body),
                ...below,
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              TxPrice(paid, style: ApType.row),
              if (quantity != 1 && item.unitPrice != null)
                note('${item.quantity} ×', item.unitPrice),
              if (item.netAmount != null &&
                  item.subtotal != null &&
                  item.netAmount != item.subtotal)
                note(trKey('uiAppTxOriginalPrice'), item.subtotal),
            ],
          ),
        ],
      ),
    );
  }
}

/// 收據最下面的總額、禮券折抵與實付。
class ReceiptTotals extends StatelessWidget {
  const ReceiptTotals({
    super.key,
    required this.count,
    required this.total,
    required this.voucher,
    required this.paid,
    required this.linked,
  });

  /// 品項有幾個。
  final int count;
  final num? total;
  final num voucher;
  final num? paid;

  /// 綁到支出才知道實付多少。
  final bool linked;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Divider(height: 17, color: context.ap.line),
      for (final (label, amount, strong) in [
        if (count > 0 || total != null)
          (
            count == 0
                ? trKey('featuresInvoicesInvoiceTotal')
                : '${trKey('featuresInvoicesInvoiceTotal')}'
                      '（${trKey('uiAppTxItemCount', {'count': count})}）',
            total,
            voucher <= 0,
          ),
        if (voucher > 0)
          (trKey('featuresInvoicesVoucherAmount'), -voucher, false),
        if (linked && (voucher > 0 || paid != total))
          (trKey('featuresInvoicesPaidAmount'), paid, true),
      ])
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: ApType.body.copyWith(color: context.ap.text2),
                ),
              ),
              TxPrice(amount, style: strong ? ApType.amountRow : ApType.row),
            ],
          ),
        ),
    ],
  );
}
