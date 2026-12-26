import '../../l10n.dart';
import '../../models.dart';

/// `AB-00150120`。
String invoiceNumberText(String number) => number.replaceFirstMapped(
  RegExp(r'^([A-Z]{2})(\d{8})$'),
  (match) => '${match[1]}-${match[2]}',
);

/// 清單裡的一張發票。
class Invoice {
  Invoice.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      number = '${json['invoiceNumber'] ?? ''}',
      issueDate = '${json['issueDate'] ?? ''}',
      sellerName = '${json['sellerName'] ?? ''}'.trim(),
      total = json['invoiceTotal'] as num,
      transactionId = json['transactionId'] as String?,
      paidAmount = json['paidAmount'] as num?,
      voucherAmount = json['voucherAmount'] as num?,
      covered = json['fullyVoucherCovered'] == true,
      linked = json['bindingStatus'] == 'linked',
      matchReason = json['matchReason'] as String?,
      allocationMethod = '${json['allocationMethod'] ?? 'proportional'}',
      ignored = json['ignored'] == true;

  final String id;
  final String number;

  /// YYYY-MM-DD
  final String issueDate;
  final String sellerName;
  final num total;

  /// 綁到哪一筆支出。
  final String? transactionId;

  /// 那一筆支出記了多少錢，還沒綁定時是 null。
  final num? paidAmount;
  final num? voucherAmount;

  /// 整張用禮券付清，沒有實際付錢。
  final bool covered;
  final bool linked;

  /// 伺服器沒有自動綁定的原因。
  final String? matchReason;

  /// proportional 或 manual。
  final String allocationMethod;

  /// 使用者選了不處理。
  final bool ignored;

  /// 等使用者決定的發票，和伺服器的 `counts.pending`、首頁的數字用同一個規則。
  bool get pending => !linked && !covered && !ignored;

  String get shop =>
      sellerName.isEmpty ? trKey('featuresInvoicesUnknownSeller') : sellerName;
}

class InvoiceItem extends InvoiceLine {
  InvoiceItem.fromJson(super.json)
    : manualAmount = json['manualAmount'] as num?,
      super.fromJson();

  /// 自己填的實付，沒填過是 null。
  final num? manualAmount;
}

/// 一張發票的全部內容。
class InvoiceDetail extends Invoice {
  InvoiceDetail.fromJson(super.json)
    : allocationPending = json['allocationStatus'] == 'pending',
      unallocated = json['unallocatedAmount'] as num? ?? 0,
      items = [
        for (final item in (json['items'] as List? ?? const []).cast<Map>())
          InvoiceItem.fromJson(item.cast<String, dynamic>()),
      ],
      super.fromJson();

  /// 品項的實付還沒填完整。
  final bool allocationPending;
  final num unallocated;
  final List<InvoiceItem> items;
}

typedef InvoiceCounts = ({int total, int linked, int unlinked, int pending});

InvoiceCounts invoiceCounts(Map<String, dynamic> json) => (
  total: json['total'] as int,
  linked: json['linked'] as int,
  unlinked: json['unlinked'] as int,
  pending: json['pending'] as int,
);

/// 發票存摺的連線。
typedef InvoiceSettings = ({
  /// 伺服器設定過加密金鑰，才能連發票存摺。
  bool configured,
  bool connected,
  String allocationMethod,
});

InvoiceSettings invoiceSettings(Map<String, dynamic> json) => (
  configured: json['configured'] as bool,
  connected: json['connected'] as bool,
  allocationMethod: '${json['allocationMethod'] ?? 'proportional'}',
);

/// 可以綁定的一筆支出，只留提示與畫面用得到的。
typedef ExpenseRef = ({String id, String date, num amount, String note});
