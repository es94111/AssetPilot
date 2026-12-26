import '../../api_client.dart';
import '../../l10n.dart';
import '../../offline/connectivity_service.dart';
import '../../ui/ui.dart';
import '../add/plain_error.dart';
import '../transactions/tx_filter.dart' show txToday;
import 'invoice_match.dart';
import 'invoice_models.dart';

/// 「115 年 11–12 月」。
String periodName(String period) {
  final (:year, :from, :to) = periodParts(period);
  return trKey('uiInvoicesPeriod', {'year': year, 'from': from, 'to': to});
}

/// `12/24`，不是今年的寫成 `2025/12/24`。
String invoiceDay(String date) {
  final day = DateTime.parse(date);
  final short = '${day.month}/${day.day}';
  return day.year == txToday().year ? short : '${day.year}/$short';
}

/// 句子裡的金額，跟著「隱藏金額」。
String sayAmount(num amount) =>
    amountsHidden.value ? hiddenAmount : formatMoney(amount);

String expenseName(String note) {
  final name = note.trim();
  return name.isEmpty ? trKey('uiInvoicesNoNote') : name;
}

String invoiceStatus(Invoice invoice) => trKey(
  invoice.linked
      ? 'uiInvoicesStatusLinked'
      : invoice.covered
      ? 'uiInvoicesStatusCovered'
      : invoice.ignored
      ? 'uiInvoicesStatusSkipped'
      : invoice.total == 0
      ? 'uiInvoicesStatusZero'
      : switch (invoice.matchReason) {
          'no_match' => 'uiInvoicesStatusNo_match',
          'multiple_matches' => 'uiInvoicesStatusMultiple_matches',
          'released' => 'uiInvoicesStatusReleased',
          _ => 'uiInvoicesStatusPending',
        },
);

/// 沒有成功的原因。伺服器的說明是中文，直接給人看。
String invoiceReason(Object error) => switch (error) {
  ApiException(statusCode: 0) => trKey('uiTxNoConnection'),
  ApiException(:final statusCode) when statusCode >= 500 => trKey(
    'uiInvoicesServerFailed',
  ),
  _ => plainError(error),
};

/// 送出修改。沒有網路時不送，才說得出「還沒有送出」。
Future<T> sendChange<T>(Future<T> Function() send) async {
  if (!ConnectivityService.instance.online) {
    throw AddRefusal(trKey('uiInvoicesOffline'));
  }
  try {
    return await send();
  } on ApiException catch (error) {
    // 有寫明原因的 5xx（例如發票存摺連不上）是確定沒有做，不是沒收到回應。
    if (error.statusCode >= 500 && error.code.startsWith('Invoice')) {
      throw AddRefusal(error.message);
    }
    rethrow;
  }
}
