import '../../models.dart';
import '../../ui/ui.dart';
import '../plan/recurring_fields.dart' show planCurrencies;

/// 對帳句子裡的金額。台幣平常只寫整數，這裡要看得到銀行的幾角幾分。
String exactMoney(num value, {String currency = 'TWD'}) => amountsHidden.value
    ? hiddenAmount
    : formatMoney(value, currency: currency, cents: true);

/// 台幣帳只記整數，伺服器的算法是先取兩位小數再四捨五入。
int wholeTwd(num value) => ((value * 100).round() / 100 + .5).floor();

String _code(String value) {
  final code = value.trim().toUpperCase();
  return code.isEmpty ? 'TWD' : code;
}

/// 明細的金額是哪一種錢，分不出來時是空字串，要請人選。規則和網頁相同。
///
/// OFX 有寫幣別。CSV 沒有，伺服器一律當成台幣；OFX 沒寫時也是。所以寫著台幣時還要看
/// 帳戶：外幣帳戶的明細可能是外幣，也可能是換算好的台幣。
String statementCurrency(
  String written,
  String accountId,
  List<Account>? accounts,
) {
  final code = _code(written);
  if (code != 'TWD') return RegExp(r'^[A-Z]{3}$').hasMatch(code) ? code : '';
  if (accounts == null) return '';
  final asked = accountId.isEmpty
      ? accounts
      : accounts.where((one) => one.id == accountId);
  final known = accountId.isEmpty || asked.isNotEmpty;
  return known && asked.every((one) => _code(one.currency) == 'TWD')
      ? 'TWD'
      : '';
}

Set<String> currencyChoices(String current, List<Account>? accounts) => {
  if (current.isNotEmpty) current,
  for (final one in accounts ?? const <Account>[]) _code(one.currency),
  ...planCurrencies,
};
