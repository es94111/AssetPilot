import 'package:intl/intl.dart';

import '../l10n.dart';

/// 金額的寫法，和網頁的 `lib/money.ts` 相同，兩邊用 `shared/design/money-cases.json`
/// 同一份案例測試。這裡只有純文字；畫面請用 `ApMoney` 與 `ApChange`，才會跟著隱藏金額。

/// 正負號怎麼寫。
enum ApSign {
  /// 負數才寫 `−`。
  auto,

  /// 正數寫 `+`，負數寫 `−`，零不寫。
  always,

  /// 都不寫。
  never,
}

/// 隱藏金額時固定顯示的內容，不透露位數。
const hiddenAmount = '•••••';

const _wholeCurrencies = {'TWD', 'JPY', 'KRW'};

final _whole = NumberFormat('#,##0', appIntlLocaleTag);
final _cents = NumberFormat('#,##0.00', appIntlLocaleTag);

/// 幣別的寫法。沒有通用符號的幣別寫代碼加一個空格。
String currencyMark(String currency) => switch (currency.trim().toUpperCase()) {
  'TWD' || '' => 'NT\$',
  'USD' => 'US\$',
  'JPY' => '¥',
  'KRW' => '₩',
  final code => '$code ',
};

String _signed(num value, String digits, ApSign sign, {String mark = ''}) {
  final zero = !digits.contains(RegExp('[1-9]'));
  final prefix = zero || sign == ApSign.never
      ? ''
      : value < 0
      ? '−'
      : sign == ApSign.always
      ? '+'
      : '';
  return '$prefix$mark$digits';
}

/// `−170`、`+68,500`、`US$12.50`。台幣預設不寫幣別，[symbol] 為 true 時寫 `NT$`；
/// 外幣一定寫。[cents] 為 true 時，台幣有小數也寫兩位，和 [formatPrice] 相同。
String formatMoney(
  num value, {
  String currency = 'TWD',
  ApSign sign = ApSign.auto,
  bool symbol = false,
  bool cents = false,
}) {
  final code = currency.trim().isEmpty ? 'TWD' : currency.trim().toUpperCase();
  final digits =
      _wholeCurrencies.contains(code) &&
          !(cents && (value.abs() * 100).round() % 100 != 0)
      ? _whole.format(value.abs().round())
      : _cents.format(value.abs());
  return _signed(
    value,
    digits,
    sign,
    mark: symbol || code != 'TWD' ? currencyMark(code) : '',
  );
}

/// 有金額但不到最小單位時寫 `< 1`，不要看起來像 0。換算成大面額的幣別時會遇到，
/// 和網頁的 `formatTiny` 相同。
String formatTiny(num value, {String currency = 'TWD'}) {
  final text = formatMoney(value, currency: currency);
  if (value <= 0 || text.contains(RegExp('[1-9]'))) return text;
  return '< ${formatMoney(text.contains('.') ? 0.01 : 1, currency: currency)}';
}

/// 圖表軸、句子、放不下的地方：`185.9 萬`、`1.23 億`。未滿一萬寫完整。
String formatShort(num value, {ApSign sign = ApSign.auto, String mark = ''}) {
  final size = value.abs();
  String digits;
  if (size.round() < 10000) {
    digits = _whole.format(size.round());
  } else {
    final tenThousands = (size / 1000).round() / 10;
    digits = tenThousands < 10000
        ? '${_trim(tenThousands, 1)} 萬'
        : '${_trim(size / 100000000, 2)} 億';
  }
  return _signed(value, digits, sign, mark: mark);
}

String _trim(num value, int places) =>
    NumberFormat('#,##0.${'#' * places}', appIntlLocaleTag).format(value);

/// 每股價格：有小數就寫兩位，整數價不寫。
String formatPrice(num value) {
  final cents = (value.abs() * 100).round();
  final digits = cents % 100 == 0
      ? _whole.format(cents ~/ 100)
      : _cents.format(cents / 100);
  return _signed(value, digits, ApSign.auto);
}

/// `31.06%`。正負由 `ApChange` 的 ▲▼ 表示，這裡不寫。
String formatPercent(num value) => '${_cents.format(value.abs())}%';
