import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n.dart';
import 'theme.dart';
import 'ui/money_format.dart' show hiddenAmount;
import 'ui/preferences.dart';

/// 舊頁面的金額與顏色格式化工具。新的頁面請用 `ui/money.dart`。
///
/// 隱藏金額時，[twd]、[money]、[sharePrice]、[signed] 一律回傳 `•••••`。
/// 不該跟著隱藏的地方（桌面小工具有自己的設定）用 [plainTwd] 與 [plainMoney]。

String _unlessHidden(String Function() text) =>
    amountsHidden.value ? hiddenAmount : text();

/// 格式化為 TWD 整數金額：NT$ 1,234
String twd(num v) => _unlessHidden(() => plainTwd(v));

String plainTwd(num v) => NumberFormat.currency(
  locale: appIntlLocaleTag,
  symbol: 'NT\$ ',
  decimalDigits: 0,
).format(v);

/// 千分位整數
String intFmt(num v) => NumberFormat.decimalPattern(appIntlLocaleTag).format(v);

/// 依貨幣格式化（小數兩位，TWD 不顯示小數）
String money(num v, String currency) =>
    _unlessHidden(() => plainMoney(v, currency));

String plainMoney(num v, String currency) {
  final normalized = currency.trim().toUpperCase();
  if (normalized == 'TWD') return plainTwd(v);
  return NumberFormat.currency(
    locale: appIntlLocaleTag,
    symbol: '$normalized ',
    decimalDigits: 2,
  ).format(v);
}

/// 每股價格：股價、均價。台股也有小數（68.4、22.85），不能像金額一樣取整數。
String sharePrice(num v, String currency) {
  if (amountsHidden.value) return hiddenAmount;
  final normalized = currency.trim().toUpperCase();
  final cents = (v * 100).round();
  if (normalized != 'TWD' || cents % 100 == 0) return money(v, currency);
  return NumberFormat.currency(
    locale: appIntlLocaleTag,
    symbol: 'NT\$ ',
    decimalDigits: 2,
  ).format(v);
}

/// 帶正負號的金額（用於損益）：+1,234 / -567
String signed(num v) {
  if (amountsHidden.value) return hiddenAmount;
  final formatted = NumberFormat.decimalPattern(appIntlLocaleTag)
      .format(v.abs());
  if (v > 0) return '+$formatted';
  if (v < 0) return '−$formatted';
  return formatted;
}

/// 解析 `#RRGGBB` 顏色字串，失敗時使用「其他」的顏色。
Color parseColor(String hex) {
  var h = hex.replaceAll('#', '').trim();
  if (h.length == 6) h = 'FF$h';
  final value = int.tryParse(h, radix: 16);
  return value == null ? ApPalette.light.catOther : Color(value);
}

/// 損益顏色：預設紅漲綠跌，零值使用次要文字色。
Color plColor(num v, BuildContext context) {
  final semantic = apTokens(context);
  if (v > 0) return semantic.profit;
  if (v < 0) return semantic.loss;
  return Theme.of(context).colorScheme.onSurfaceVariant;
}

/// 收入是藍色，支出是一般文字色。
Color flowColor({required bool income, required BuildContext context}) {
  final semantic = apTokens(context);
  if (income) return semantic.income;
  return semantic.expense;
}

/// 淨額／總覽統計語義色。
Color netColor(BuildContext context) => apTokens(context).net;
