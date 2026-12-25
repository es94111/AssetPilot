import 'package:flutter/widgets.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../add/amount_expression.dart' show isWholeCurrency;

const accountCurrencies = [
  'TWD',
  'USD',
  'JPY',
  'EUR',
  'CNY',
  'HKD',
  'GBP',
  'AUD',
];

/// 「USD 美元」。沒有中文名稱的只寫代碼。
String currencyName(String code) => switch (code) {
  'TWD' => trKey('uiAppAccCurTWD'),
  'USD' => trKey('uiAppAccCurUSD'),
  'JPY' => trKey('uiAppAccCurJPY'),
  'EUR' => trKey('uiAppAccCurEUR'),
  'CNY' => trKey('uiAppAccCurCNY'),
  'HKD' => trKey('uiAppAccCurHKD'),
  'GBP' => trKey('uiAppAccCurGBP'),
  'AUD' => trKey('uiAppAccCurAUD'),
  _ => code,
};

/// 帳戶表單的內容與檢查。
class AccountFields {
  AccountFields(Account? account)
    : _category = account?.category ?? 'bank',
      currency = account?.currency ?? 'TWD',
      _openingCurrency = account?.currency,
      linkedBankId = account?.linkedBankId ?? '',
      exclude = account?.excludeFromTotal ?? false,
      active = account?.isActive ?? true,
      _opening = account?.initialBalance,
      name = TextEditingController(text: account?.name),
      feeRate = TextEditingController(text: _plain(account?.overseasFeeRate)),
      closingDay = TextEditingController(
        text: _plain(account?.statementClosingDay),
      ) {
    final start = _opening;
    if (start == null) return;
    _showOpening(start);
  }

  String _category;
  String currency;
  String linkedBankId;
  bool exclude;
  bool active;

  /// 原本的初始餘額。沒有改過就原樣送回，不會因為小數被改掉。
  final num? _opening;
  final String? _openingCurrency;
  String _openingText = '';

  final TextEditingController name;
  final opening = TextEditingController();
  final TextEditingController feeRate;
  final TextEditingController closingDay;
  final nameFocus = FocusNode();
  final openingFocus = FocusNode();
  final feeFocus = FocusNode();
  final closingFocus = FocusNode();

  bool get isCard => _category == 'credit_card';

  String get category => _category;

  /// 信用卡的初始餘額寫成欠款，正負和其他帳戶相反。沒改過的金額跟著換寫法，
  /// 存回去的還是同一個數字。
  set category(String next) {
    final kept = _openingKept;
    _category = next;
    if (kept) _showOpening(_opening!);
  }

  void _showOpening(num value) {
    opening.text = _number(isCard && value != 0 ? -value : value);
    _openingText = opening.text;
  }

  static String _plain(num? value) =>
      value == null || value == 0 ? '' : _number(value);

  static String _number(num value) =>
      value == value.roundToDouble() ? '${value.round()}' : '$value';

  static String _clean(TextEditingController field) => field.text
      .trim()
      .replaceAll(',', '')
      .replaceAll('−', '-')
      .replaceAllMapped(
        RegExp('[０-９．]'),
        (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xFEE0),
      );

  bool get _openingKept => _opening != null && opening.text == _openingText;

  String? get nameProblem =>
      name.text.trim().isEmpty ? 'uiAppAccNeedName' : null;

  // 台幣、日圓、韓元是整數，其他幣別兩位小數。多的先擋下，存進去的才和畫面相同。
  // 沒改過的舊金額不擋；換了幣別就要重新檢查。
  String? get openingProblem {
    final text = _clean(opening);
    if (text.isEmpty || (_openingKept && currency == _openingCurrency)) {
      return null;
    }
    final number = RegExp(r'^-?\d{1,12}(?:\.(\d*))?$').firstMatch(text);
    if (number == null) return 'uiAppAccBadOpening';
    final cents = (number[1] ?? '').replaceFirst(RegExp(r'0+$'), '');
    if (isWholeCurrency(currency)) {
      return cents.isEmpty ? null : 'uiAppAccBadOpeningWhole';
    }
    return cents.length <= 2 ? null : 'uiAppAccBadOpeningCents';
  }

  String? get closingProblem {
    final text = _clean(closingDay);
    final day = int.tryParse(text);
    return !isCard || text.isEmpty || (day != null && day >= 1 && day <= 31)
        ? null
        : 'uiAppAccBadClosing';
  }

  String? get feeProblem {
    final text = _clean(feeRate);
    final rate = num.tryParse(text);
    return !isCard ||
            text.isEmpty ||
            (rate != null && rate.isFinite && rate >= 0 && rate <= 100)
        ? null
        : 'uiAppAccBadFee';
  }

  /// 第一個要修正的欄位。
  FocusNode? get firstProblem => nameProblem != null
      ? nameFocus
      : openingProblem != null
      ? openingFocus
      : closingProblem != null
      ? closingFocus
      : feeProblem != null
      ? feeFocus
      : null;

  num get _openingValue {
    if (_openingKept) return _opening!;
    final typed = num.tryParse(_clean(opening)) ?? 0;
    // 0 不寫成 -0。
    return isCard && typed != 0 ? -typed : typed;
  }

  /// 送給伺服器的內容。信用卡的欄位只有信用卡才送。
  Map<String, dynamic> body() => {
    'name': name.text.trim(),
    'category': category,
    'currency': currency,
    'initialBalance': _openingValue,
    'excludeFromTotal': exclude,
    if (isCard) ...{
      'isActive': active,
      'linkedBankId': linkedBankId.isEmpty ? null : linkedBankId,
      'overseasFeeRate': num.tryParse(_clean(feeRate)),
      'statementClosingDay': int.tryParse(_clean(closingDay)),
    },
  };

  /// 把自己改過的內容放回來，用在別的裝置也改過的時候。
  void apply(Map<String, dynamic> mine) {
    for (final MapEntry(:key, :value) in mine.entries) {
      switch (key) {
        case 'name':
          name.text = value as String;
        case 'category':
          category = value as String;
        case 'currency':
          currency = value as String;
        case 'excludeFromTotal':
          exclude = value as bool;
        case 'isActive':
          active = value as bool;
        case 'linkedBankId':
          linkedBankId = value as String? ?? '';
        case 'overseasFeeRate':
          feeRate.text = _plain(value as num?);
        case 'statementClosingDay':
          closingDay.text = _plain(value as num?);
      }
    }
    // 信用卡的初始餘額正負相反，要等種類確定才能換算。
    if (mine['initialBalance'] case final num value) {
      opening.text = _number(isCard ? -value : value);
    }
  }

  void dispose() {
    for (final field in [name, opening, feeRate, closingDay]) {
      field.dispose();
    }
    for (final node in [nameFocus, openingFocus, feeFocus, closingFocus]) {
      node.dispose();
    }
  }
}
