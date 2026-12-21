import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../brand.dart';
import '../format.dart';
import '../l10n.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

class TransactionDetailScreen extends StatelessWidget {
  final Txn transaction;
  final String categoryName;
  final String accountName;
  final String transferAccountName;
  final Future<void> Function()? onEdit;

  const TransactionDetailScreen({
    super.key,
    required this.transaction,
    required this.categoryName,
    required this.accountName,
    this.transferAccountName = '',
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final readOnly = ApiClient.instance.activeLedgerReadOnly;
    final color = flowColor(
      income: transaction.type == 'income' || transaction.type == 'transfer_in',
      context: context,
    );
    final details = <(String, String)>[
      (trKey('featuresCommonDate'), transaction.date),
      (trKey('featuresCommonType'), _typeLabel(transaction.type)),
      (trKey('featuresRecurringCategory'), categoryName),
      if (accountName.isNotEmpty) (trKey('featuresCommonAccount'), accountName),
      if (transferAccountName.isNotEmpty)
        (trKey('featuresTransactionsTransfer'), transferAccountName),
      (
        trKey('featuresCommonNote'),
        transaction.note.isEmpty
            ? trKey('featuresCommonNotRecorded')
            : transaction.note,
      ),
      if (transaction.excludeFromStats)
        (trKey('featuresCommonExcludeFromStats'), '✓'),
      if (transaction.isFxFee)
        (trKey('featuresTransactionsFxFee'), twd(transaction.fxFee)),
      if (transaction.attachmentCount > 0)
        (
          trKey('featuresTransactionsPhotoCount', {
            'count': transaction.attachmentCount,
          }),
          '${transaction.attachmentCount}',
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(trKey('uxTransactionDetailTitle')),
        actions: [
          if (!readOnly &&
              onEdit != null &&
              transaction.type != 'transfer' &&
              transaction.type != 'transfer_in' &&
              transaction.type != 'transfer_out' &&
              !transaction.isFxFee)
            IconButton(
              tooltip: trKey('commonEdit'),
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(ApSpace.lg),
        children: [
          LedgerCard(
            padding: const EdgeInsets.all(ApSpace.xl),
            borderRadius: ApRadius.rXl,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF753249), Color(0xFF994261), Color(0xFF804052)],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const ApIcon(
                      ApIconName.category,
                      size: 20,
                      color: Colors.white,
                    ),
                    const SizedBox(width: ApSpace.sm),
                    Expanded(
                      child: Text(
                        categoryName,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(color: Colors.white),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: ApSpace.md),
                TransactionAmount(transaction, color: color),
              ],
            ),
          ),
          const SizedBox(height: ApSpace.md),
          LedgerCard(
            child: Column(
              children: [
                for (final (label, value) in details)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: ApSpace.sm),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 112,
                          child: Text(
                            label,
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        ),
                        Expanded(child: Text(value, textAlign: TextAlign.end)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _typeLabel(String type) => switch (type) {
    'income' => trKey('featuresTransactionsTypeLabelsIncome'),
    'expense' => trKey('featuresTransactionsTypeLabelsExpense'),
    'transfer_in' => trKey('featuresTransactionsTypeLabelsTransfer_in'),
    'transfer_out' => trKey('featuresTransactionsTypeLabelsTransfer_out'),
    _ => trKey('featuresTransactionsTransfer'),
  };
}
