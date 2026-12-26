import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../transaction_detail_screen.dart';
import 'invoice_models.dart';
import 'invoice_words.dart';
import 'invoices_store.dart';

/// 已經綁到哪一筆支出，按了就打開那一筆。
class LinkedTo extends StatefulWidget {
  const LinkedTo({
    super.key,
    required this.store,
    required this.invoice,
    required this.onBack,
  });

  final InvoicesStore store;
  final InvoiceDetail invoice;

  /// 看完回來。那一筆可能改了金額或刪掉了。
  final VoidCallback onBack;

  @override
  State<LinkedTo> createState() => _LinkedToState();
}

class _LinkedToState extends State<LinkedTo> {
  Txn? _expense;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final expense = Txn.fromJson(
        await widget.store.run(
          () => ApiClient.instance.transactionDetail(
            widget.invoice.transactionId!,
          ),
        ),
      );
      if (mounted) setState(() => _expense = expense);
    } catch (_) {
      // 讀不到時仍然可以打開那一筆，那一頁會說明原因。
    }
  }

  Future<void> _open() async {
    final invoice = widget.invoice;
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        builder: (_) => TransactionDetailScreen(
          transaction:
              _expense ??
              Txn.fromJson({
                'id': invoice.transactionId,
                'type': 'expense',
                'date': invoice.issueDate,
                'amount': invoice.paidAmount,
              }),
        ),
      ),
    );
    if (!mounted) return;
    unawaited(_load());
    widget.onBack();
  }

  @override
  Widget build(BuildContext context) {
    final expense = _expense;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Semantics(
          header: true,
          child: Text(trKey('uiInvoicesLinkedTo'), style: ApType.section),
        ),
        ApCard.rows(
          rows: [
            ApRow(
              title: expense == null
                  ? trKey('uiInvoicesOpenExpense')
                  : expenseName(expense.note),
              subtitle: expense == null ? null : invoiceDay(expense.date),
              amount: expense == null
                  ? null
                  : ApMoney.flow(expense.amount, ApFlow.expense),
              chevron: true,
              onTap: _open,
            ),
          ],
        ),
      ],
    );
  }
}
