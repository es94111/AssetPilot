import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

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
  final List<Category> categories;
  final bool canWrite;
  final Future<bool> Function() onBindingChanged;
  final VoidCallback onItemCategoriesChanged;

  const TransactionInvoiceSheet({
    super.key,
    required this.invoice,
    required this.transactionId,
    required this.ledgerId,
    required this.categoryNames,
    required this.categories,
    required this.canWrite,
    required this.onBindingChanged,
    required this.onItemCategoriesChanged,
  });

  @override
  State<TransactionInvoiceSheet> createState() =>
      _TransactionInvoiceSheetState();
}

class _TransactionInvoiceSheetState extends State<TransactionInvoiceSheet> {
  late Future<TransactionInvoiceDetail?> _future;
  Future<bool>? _refresh;
  TransactionInvoiceDetail? _updatedDetail;
  String? _savingItemId;
  String? _pendingCategoryId;
  String _saveError = '';
  bool _saved = false;
  int _categorySaveAttempt = 0;
  bool _bindingChanged = false;

  bool get _editable =>
      widget.canWrite && widget.categories.isNotEmpty && !_bindingChanged;

  String _categoryLabel(Category category) {
    final parent = widget.categories
        .where((candidate) => candidate.id == category.parentId)
        .firstOrNull;
    return parent == null ? category.name : '${parent.name} › ${category.name}';
  }

  Future<void> _changeItemCategory(InvoiceLine item, String? categoryId) async {
    final api = ApiClient.instance;
    if (_savingItemId != null ||
        item.id.isEmpty ||
        categoryId == item.categoryId ||
        api.activeLedgerId != widget.ledgerId) {
      return;
    }
    setState(() {
      _savingItemId = item.id;
      _pendingCategoryId = categoryId;
      _saveError = '';
      _saved = false;
    });
    try {
      final json = await api.updateInvoiceItemCategory(
        widget.invoice.id,
        item.id,
        categoryId,
      );
      if (!mounted || api.activeLedgerId != widget.ledgerId) return;
      final next = TransactionInvoiceDetail.fromJson(json);
      if (next.invoice.id != widget.invoice.id ||
          next.transactionId != widget.transactionId) {
        setState(() {
          _bindingChanged = true;
          _updatedDetail = null;
          _refresh = widget.onBindingChanged();
        });
        return;
      }
      widget.onItemCategoriesChanged();
      setState(() {
        _updatedDetail = next;
        _saved = true;
      });
    } on ApiException catch (error) {
      if (!mounted || api.activeLedgerId != widget.ledgerId) return;
      if (error.statusCode == 404) {
        setState(() {
          _bindingChanged = true;
          _updatedDetail = null;
          _refresh = widget.onBindingChanged();
        });
      } else {
        setState(() => _saveError = error.message);
      }
    } catch (_) {
      if (!mounted || api.activeLedgerId != widget.ledgerId) return;
      setState(
        () => _saveError = trKey('featuresInvoicesDetailUnavailable'),
      );
    } finally {
      if (mounted) {
        setState(() {
          _savingItemId = null;
          _pendingCategoryId = null;
          // Force the dropdown to rebuild from the saved value; its form
          // state otherwise keeps showing the rejected selection.
          _categorySaveAttempt += 1;
        });
      }
    }
  }

  Widget _itemCategory(InvoiceLine item) {
    if (!_editable || item.id.isEmpty) {
      return Text(
        widget.categoryNames[item.categoryId] ??
            trKey('featuresInvoicesUseTransactionCategory'),
      );
    }
    final value = _savingItemId == item.id
        ? _pendingCategoryId
        : item.categoryId;
    final known = widget.categories.any((category) => category.id == value);
    return Padding(
      padding: const EdgeInsets.only(top: ApSpace.sm),
      child: DropdownButtonFormField<String?>(
        key: ValueKey(
          'invoice-item-category-${item.id}-$value-$_categorySaveAttempt',
        ),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: trKey('featuresInvoicesItemCategoryInput', {
            'name': item.name,
          }),
          border: const OutlineInputBorder(),
        ),
        items: [
          DropdownMenuItem<String?>(
            value: null,
            child: Text(trKey('featuresInvoicesUseTransactionCategory')),
          ),
          for (final category in widget.categories)
            DropdownMenuItem<String?>(
              value: category.id,
              child: Text(_categoryLabel(category)),
            ),
          if (value != null && !known)
            DropdownMenuItem<String?>(
              value: value,
              child: Text(widget.categoryNames[value] ?? value),
            ),
        ],
        onChanged: _savingItemId != null
            ? null
            : (categoryId) => _changeItemCategory(item, categoryId),
      ),
    );
  }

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
    return PopScope(
      canPop: _savingItemId == null,
      child: FractionallySizedBox(
        heightFactor: 0.85,
        child: FutureBuilder<TransactionInvoiceDetail?>(
          future: _future,
          builder: (context, snapshot) {
            final loaded = snapshot.connectionState == ConnectionState.done;
            final sameLedger =
                ApiClient.instance.activeLedgerId == widget.ledgerId;
            final detail = loaded && sameLedger && !_bindingChanged
                ? (_updatedDetail ?? snapshot.data)
                : null;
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
                        onPressed: _savingItemId != null
                            ? null
                            : () => Navigator.of(context).pop(),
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
                        if (detail.allocationStatus == 'pending')
                          Text(trKey('featuresInvoicesPendingAllocation')),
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
                              if (!_editable || item.id.isEmpty)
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
                          if (_editable && item.id.isNotEmpty)
                            _itemCategory(item),
                        ],
                        if (_savingItemId != null)
                          Semantics(
                            liveRegion: true,
                            child: Text(trKey('commonSaving')),
                          )
                        else if (_saved)
                          Semantics(
                            liveRegion: true,
                            child: Text(trKey('featuresInvoicesSaved')),
                          ),
                        if (_saveError.isNotEmpty)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _saveError,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
      ),
      ),
    );
  }
}
