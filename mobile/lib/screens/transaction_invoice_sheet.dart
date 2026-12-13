import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../api_client.dart';
import '../format.dart';
import '../l10n.dart';
import '../models.dart';
import '../theme.dart';

String _seller(LinkedInvoiceSummary invoice) => invoice.sellerName.isEmpty
    ? trKey('featuresInvoicesUnknownSeller')
    : invoice.sellerName;

String _displayAmount(num? amount) {
  if (amount == null) return '—';
  if (amount % 1 == 0) return twd(amount);
  return NumberFormat.currency(
    locale: appIntlLocaleTag,
    symbol: 'NT\$ ',
    decimalDigits: 2,
  ).format(amount);
}

class TransactionInvoiceButton extends StatelessWidget {
  final LinkedInvoiceSummary invoice;
  final VoidCallback onOpen;

  const TransactionInvoiceButton({
    super.key,
    required this.invoice,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final seller = _seller(invoice);
    return Tooltip(
      message: trKey('featuresInvoicesOpenDetail', {
        'number': invoice.invoiceNumber,
        'seller': seller,
      }),
      child: TextButton.icon(
        onPressed: onOpen,
        style: TextButton.styleFrom(
          alignment: AlignmentDirectional.centerStart,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: ApSpace.xs),
        ),
        icon: const Icon(Icons.receipt_long_outlined, size: 18),
        label: Text('${invoice.invoiceNumber} · $seller'),
      ),
    );
  }
}

class TransactionInvoiceSheet extends StatefulWidget {
  final LinkedInvoiceSummary invoice;
  final String transactionId;
  final String ledgerId;
  final Map<String, String> categoryNames;
  final Future<bool> Function() onBindingChanged;

  const TransactionInvoiceSheet({
    super.key,
    required this.invoice,
    required this.transactionId,
    required this.ledgerId,
    required this.categoryNames,
    required this.onBindingChanged,
  });

  @override
  State<TransactionInvoiceSheet> createState() =>
      _TransactionInvoiceSheetState();
}

class _TransactionInvoiceSheetState extends State<TransactionInvoiceSheet> {
  late Future<TransactionInvoiceDetail?> _future;
  Future<bool>? _refresh;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<TransactionInvoiceDetail?> _load() async {
    final api = ApiClient.instance;
    if (api.activeLedgerId != widget.ledgerId) return null;
    TransactionInvoiceDetail? detail;
    try {
      final json = await api.invoiceDetail(widget.invoice.id);
      detail = TransactionInvoiceDetail.fromJson(json);
    } on ApiException catch (error) {
      if (error.statusCode != 404) rethrow;
    }
    if (!mounted || api.activeLedgerId != widget.ledgerId) return null;
    if (detail?.invoice.id == widget.invoice.id &&
        detail?.transactionId == widget.transactionId) {
      return detail;
    }
    _refresh = widget.onBindingChanged();
    return null;
  }

  Widget _bindingRefreshStatus(Future<bool> refresh) {
    return FutureBuilder<bool>(
      future: refresh,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Semantics(
            liveRegion: true,
            child: Text(trKey('featuresInvoicesRefreshingTransactions')),
          );
        }
        if (snapshot.data == true) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(trKey('featuresInvoicesTransactionsRefreshFailed')),
            ),
            OutlinedButton(
              onPressed: () => setState(() {
                _refresh = widget.onBindingChanged();
              }),
              child: Text(trKey('mobileLegacyRetry')),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      heightFactor: 0.85,
      child: FutureBuilder<TransactionInvoiceDetail?>(
        future: _future,
        builder: (context, snapshot) {
          final loaded = snapshot.connectionState == ConnectionState.done;
          final sameLedger =
              ApiClient.instance.activeLedgerId == widget.ledgerId;
          final detail = loaded && sameLedger ? snapshot.data : null;
          final invoice = detail?.invoice ?? widget.invoice;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: ApSpace.lg),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        trKey('featuresInvoicesDetailTitle'),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: trKey('featuresInvoicesCloseDetail'),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(ApSpace.lg),
                  children: [
                    if (sameLedger) ...[
                      Text('${invoice.invoiceNumber} · ${_seller(invoice)}'),
                      const SizedBox(height: ApSpace.sm),
                    ],
                    if (!sameLedger)
                      Text(trKey('featuresInvoicesBindingChanged'))
                    else if (!loaded)
                      Semantics(
                        liveRegion: true,
                        child: Text(trKey('featuresInvoicesLoading')),
                      )
                    else if (snapshot.hasError) ...[
                      Semantics(
                        liveRegion: true,
                        child: Text(trKey('featuresInvoicesDetailUnavailable')),
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: OutlinedButton(
                          onPressed: () => setState(() {
                            _future = _load();
                          }),
                          child: Text(trKey('mobileLegacyRetry')),
                        ),
                      ),
                    ] else if (detail == null) ...[
                      Semantics(
                        liveRegion: true,
                        child: Text(trKey('featuresInvoicesBindingChanged')),
                      ),
                      if (_refresh case final refresh?)
                        _bindingRefreshStatus(refresh),
                    ] else ...[
                      Text(
                        trKey('featuresInvoicesIssueDate', {
                          'date': detail.issueDate,
                        }),
                      ),
                      const SizedBox(height: ApSpace.sm),
                      for (final field in [
                        ('featuresInvoicesInvoiceTotal', detail.invoiceTotal),
                        ('featuresInvoicesPaidAmount', detail.paidAmount),
                        ('featuresInvoicesVoucherAmount', detail.voucherAmount),
                      ])
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: ApSpace.xs,
                          ),
                          child: Wrap(
                            spacing: ApSpace.sm,
                            children: [
                              Text(trKey(field.$1)),
                              Text(_displayAmount(field.$2)),
                            ],
                          ),
                        ),
                      const SizedBox(height: ApSpace.sm),
                      Text(
                        trKey('featuresInvoicesItemsTitle'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (detail.items.isEmpty)
                        Text(trKey('featuresInvoicesNoItems')),
                      for (final item in detail.items) ...[
                        const Divider(),
                        Text(
                          item.name,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        Wrap(
                          spacing: ApSpace.sm,
                          runSpacing: ApSpace.xs,
                          children: [
                            if (item.quantity != null)
                              Text(
                                trKey('featuresInvoicesItemQuantity', {
                                  'quantity': item.quantity!,
                                }),
                              ),
                            if (item.unitPrice != null)
                              Text(
                                trKey('featuresInvoicesItemUnitPrice', {
                                  'amount': _displayAmount(item.unitPrice),
                                }),
                              ),
                            Text(
                              item.subtotal == null
                                  ? trKey('featuresInvoicesUnknownSubtotal')
                                  : trKey('featuresInvoicesItemSubtotal', {
                                      'amount': _displayAmount(item.subtotal),
                                    }),
                            ),
                            Text(
                              widget.categoryNames[item.categoryId] ??
                                  trKey(
                                    'featuresInvoicesUseTransactionCategory',
                                  ),
                            ),
                            if (item.netAmount != null)
                              Text(
                                trKey('featuresInvoicesItemAmount', {
                                  'amount': _displayAmount(item.netAmount),
                                }),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
