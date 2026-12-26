import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../transactions/receipt_parts.dart';
import '../transactions/tx_paper.dart';
import '../transactions/tx_refs.dart';
import 'invoice_models.dart';

/// 發票的內容，和交易明細裡的收據同一個樣子。這裡只給人看，改分類在下面的
/// 「付款與品項分類」。
class InvoiceSlip extends StatelessWidget {
  const InvoiceSlip({super.key, required this.invoice, required this.refs});

  final InvoiceDetail invoice;
  final TxRefs? refs;

  String _category(String id) {
    final path = refs?.categoryPath(id) ?? '';
    return path.isEmpty ? trKey('uiTxChosenCategory') : path;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return TxPaper(
      header: ReceiptHeader(number: invoice.number),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (invoice.items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                trKey('featuresInvoicesNoItems'),
                style: ApType.body.copyWith(color: p.text2),
              ),
            ),
          for (final item in invoice.items)
            MergeSemantics(
              child: ReceiptLine(
                item,
                below: [
                  if (item.categoryId case final id?)
                    Text(
                      _category(id),
                      style: ApType.sub.copyWith(color: p.text2),
                    ),
                ],
              ),
            ),
          ReceiptTotals(
            count: invoice.items.length,
            total: invoice.total,
            voucher: invoice.voucherAmount ?? 0,
            paid: invoice.paidAmount,
            linked: invoice.linked,
          ),
        ],
      ),
    );
  }
}
