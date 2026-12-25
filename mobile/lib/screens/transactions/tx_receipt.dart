import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'tx_actions.dart';
import 'tx_category_picker.dart';
import 'tx_paper.dart';
import 'tx_refs.dart';

/// 交易綁定的發票，畫成一張收據。每個品項可以單獨改分類。
class TxReceipt extends StatefulWidget {
  const TxReceipt({
    super.key,
    required this.invoice,
    required this.transactionId,
    required this.refs,
    required this.canWrite,
    required this.onBindingChanged,
    required this.onItemChanged,
  });

  final LinkedInvoiceSummary invoice;
  final String transactionId;
  final TxRefs refs;
  final bool canWrite;

  /// 發票改綁到別筆了。重新讀取這筆交易，回傳有沒有讀到。
  final Future<bool> Function() onBindingChanged;

  /// 品項分類改好了，分類報表的金額會跟著變。
  final VoidCallback onItemChanged;

  @override
  State<TxReceipt> createState() => _TxReceiptState();
}

enum _Status { loading, ready, failed, unbound }

class _TxReceiptState extends State<TxReceipt> {
  final _ledgerId = ApiClient.instance.activeLedgerId;
  _Status _status = _Status.loading;
  TransactionInvoiceDetail? _detail;

  // 改綁之後重新讀取交易：null 是讀取中。
  bool? _refreshed;
  String? _savingId;
  String? _pendingCategory;
  String? _errorId;
  String _error = '';
  String? _savedId;

  bool get _sameLedger => ApiClient.instance.activeLedgerId == _ledgerId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _status = _Status.loading);
    try {
      final detail = TransactionInvoiceDetail.fromJson(
        await ApiClient.instance.invoiceDetail(widget.invoice.id),
      );
      if (!mounted || !_sameLedger) return;
      _show(detail);
    } on ApiException catch (error) {
      if (!mounted || !_sameLedger) return;
      if (error.statusCode == 404) return _unbind();
      setState(() => _status = _Status.failed);
    } catch (_) {
      if (mounted) setState(() => _status = _Status.failed);
    }
  }

  void _show(TransactionInvoiceDetail detail) {
    if (detail.invoice.id != widget.invoice.id ||
        detail.transactionId != widget.transactionId) {
      _unbind();
      return;
    }
    setState(() {
      _detail = detail;
      _status = _Status.ready;
    });
  }

  Future<void> _unbind() async {
    setState(() {
      _status = _Status.unbound;
      _detail = null;
      _refreshed = null;
    });
    final refreshed = await widget.onBindingChanged();
    if (mounted) setState(() => _refreshed = refreshed);
  }

  Future<void> _changeCategory(InvoiceLine item) async {
    final picked = await txPickCategory(
      context,
      refs: widget.refs,
      kinds: const ['expense'],
      value: item.categoryId ?? '',
      parents: true,
      extras: [('', trKey('featuresInvoicesUseTransactionCategory'))],
      title: item.name,
    );
    final next = picked == null || picked.id.isEmpty ? null : picked.id;
    if (picked == null ||
        next == item.categoryId ||
        !mounted ||
        !_sameLedger ||
        _savingId != null) {
      return;
    }
    setState(() {
      _savingId = item.id;
      _pendingCategory = next;
      _errorId = null;
      _savedId = null;
    });
    try {
      final json = await ApiClient.instance.updateInvoiceItemCategory(
        widget.invoice.id,
        item.id,
        next,
      );
      if (!mounted || !_sameLedger) return;
      _show(TransactionInvoiceDetail.fromJson(json));
      if (_status == _Status.ready) _savedId = item.id;
      widget.onItemChanged();
    } on ApiException catch (error) {
      if (!mounted || !_sameLedger) return;
      if (error.statusCode == 404) {
        _unbind();
      } else {
        _errorId = item.id;
        _error = txErrorText(error);
      }
    } catch (error) {
      _errorId = item.id;
      _error = txErrorText(error);
    } finally {
      // 沒存成時，畫面回到原本的分類。
      if (mounted) setState(() => _savingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final invoice = _detail?.invoice ?? widget.invoice;
    final seller = invoice.sellerName.isEmpty
        ? trKey('featuresInvoicesUnknownSeller')
        : invoice.sellerName;
    return TxPaper(
      header: Column(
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
                invoice.invoiceNumber,
                style: ApType.body.copyWith(color: p.text2),
              ),
            ],
          ),
          Text(
            [
              seller,
              if (_detail case final detail? when detail.issueDate.isNotEmpty)
                trKey('featuresInvoicesIssueDate', {'date': detail.issueDate}),
            ].join(' · '),
            style: ApType.sub.copyWith(color: p.text3),
          ),
        ],
      ),
      body: switch (_status) {
        _Status.loading => Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: ApSkeleton(
            child: Column(
              spacing: 14,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (var i = 0; i < 3; i++) const ApBone()],
            ),
          ),
        ),
        _Status.failed => _Problem(
          text: trKey('featuresInvoicesDetailUnavailable'),
          onRetry: _load,
        ),
        _Status.unbound => _Problem(
          text: [
            trKey('featuresInvoicesBindingChanged'),
            if (_refreshed == null)
              trKey('featuresInvoicesRefreshingTransactions'),
            if (_refreshed == false)
              trKey('featuresInvoicesTransactionsRefreshFailed'),
          ].join('\n'),
          onRetry: _refreshed == false ? _unbind : null,
        ),
        _Status.ready => _items(context, _detail!),
      },
    );
  }

  Widget _items(BuildContext context, TransactionInvoiceDetail detail) {
    final p = context.ap;
    final voucher = detail.voucherAmount ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (detail.allocationStatus == 'pending')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              trKey('featuresInvoicesPendingAllocation'),
              style: ApType.body.copyWith(color: p.text2),
            ),
          ),
        if (detail.items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              trKey('featuresInvoicesNoItems'),
              style: ApType.body.copyWith(color: p.text2),
            ),
          ),
        for (final item in detail.items) _item(context, item),
        Divider(height: 17, color: p.line),
        for (final (key, amount, strong) in [
          if (detail.items.isNotEmpty || detail.invoiceTotal != null)
            ('featuresInvoicesInvoiceTotal', detail.invoiceTotal, voucher <= 0),
          if (voucher > 0) ('featuresInvoicesVoucherAmount', -voucher, false),
          if (voucher > 0 || detail.paidAmount != detail.invoiceTotal)
            ('featuresInvoicesPaidAmount', detail.paidAmount, true),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    key == 'featuresInvoicesInvoiceTotal' &&
                            detail.items.isNotEmpty
                        ? '${trKey(key)}（${trKey('uiAppTxItemCount', {'count': detail.items.length})}）'
                        : trKey(key),
                    style: ApType.body.copyWith(color: p.text2),
                  ),
                ),
                TxPrice(amount, style: strong ? ApType.amountRow : ApType.row),
              ],
            ),
          ),
      ],
    );
  }

  Widget _item(BuildContext context, InvoiceLine item) {
    final p = context.ap;
    final editable =
        widget.canWrite &&
        item.id.isNotEmpty &&
        widget.refs.categories.isNotEmpty;
    final saving = _savingId == item.id;
    final categoryId = saving ? _pendingCategory : item.categoryId;
    final category = categoryId == null
        ? trKey('featuresInvoicesUseTransactionCategory')
        : widget.refs.categoryPath(categoryId).ifEmpty(categoryId);
    final quantity = num.tryParse(item.quantity ?? '') ?? 1;
    // 折抵後實付和原價不同時，兩個都寫。
    final paid = item.netAmount ?? item.subtotal;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name, style: ApType.body),
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      category,
                      style: ApType.sub.copyWith(
                        color: categoryId == null ? p.text3 : p.text2,
                      ),
                    ),
                    if (editable)
                      Icon(ApIcons.chevronDown, size: 14, color: p.text3),
                    if (saving)
                      Text(
                        trKey('commonSaving'),
                        style: ApType.sub.copyWith(color: p.text3),
                      )
                    else if (_savedId == item.id)
                      Text(
                        trKey('featuresInvoicesSaved'),
                        style: ApType.sub.copyWith(color: p.text3),
                      ),
                  ],
                ),
                if (_errorId == item.id)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error,
                      style: ApType.sub.copyWith(color: p.danger),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              TxPrice(paid, style: ApType.row),
              if (quantity != 1 && item.unitPrice != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Text(
                      '${item.quantity} ×',
                      style: ApType.sub.copyWith(color: p.text3),
                    ),
                    TxPrice(
                      item.unitPrice,
                      style: ApType.sub.copyWith(color: p.text3),
                    ),
                  ],
                ),
              if (item.netAmount != null &&
                  item.subtotal != null &&
                  item.netAmount != item.subtotal)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Text(
                      trKey('uiAppTxOriginalPrice'),
                      style: ApType.sub.copyWith(color: p.text3),
                    ),
                    TxPrice(
                      item.subtotal,
                      style: ApType.sub.copyWith(color: p.text3),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
    if (!editable) return MergeSemantics(child: row);
    return MergeSemantics(
      child: Semantics(
        button: true,
        hint: trKey('uiAppTxChangeCategory'),
        child: InkWell(
          onTap: _savingId == null ? () => _changeCategory(item) : null,
          child: row,
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

class _Problem extends StatelessWidget {
  const _Problem({required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            text,
            style: ApType.body.copyWith(color: context.ap.text2),
          ),
        ),
        if (onRetry != null) ...[
          const SizedBox(height: 8),
          ApButton.outline(label: trKey('uiAppRetry'), onPressed: onRetry),
        ],
      ],
    ),
  );
}
