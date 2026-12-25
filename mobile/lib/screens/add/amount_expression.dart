import 'package:flutter/foundation.dart' show immutable, visibleForTesting;

/// 記一筆的金額算式。全程用整數分數計算，沒有浮點誤差。
///
/// 規則：
/// - 先乘除後加減，和手機計算機相同。
/// - 最後才四捨五入一次，中間不捨去：台幣 `100÷3` 是 33，`100÷3×3` 仍是 100。
/// - 台幣、日圓、韓元算到整數，其他幣別算到小數兩位。
/// - 只有加減時不會多出小數，所以照原樣保留：看到多少就存多少。
/// - 結尾的運算符號先忽略：`85＋` 就是 85。
enum AmountOp {
  add('+'),
  subtract('−'),
  multiply('×'),
  divide('÷');

  const AmountOp(this.symbol);

  final String symbol;

  bool get scales => this == multiply || this == divide;
}

enum AmountStatus { empty, ok, notPositive, divideByZero, tooBig }

/// 沒有小數點的幣別。
bool isWholeCurrency(String currency) =>
    const {'TWD', 'JPY', 'KRW'}.contains(currency.trim().toUpperCase());

int currencyDecimals(String currency) => isWholeCurrency(currency) ? 0 : 2;

/// 算完的金額。[text] 是要送出的十進位文字，沒有千分位。
@immutable
class AmountResult {
  const AmountResult(this.status, [this.text = '', this.rounded = false]);

  final AmountStatus status;
  final String text;

  /// 最後有四捨五入，畫面上的算式後面會寫 `≈`。
  final bool rounded;

  bool get ok => status == AmountStatus.ok;

  /// 送到伺服器的數字。沒有小數時是整數，其餘是最接近這串文字的數。
  num get value => ok ? num.parse(text) : 0;
}

@immutable
class AmountExpression {
  const AmountExpression._(this._numbers, this._ops);

  static const empty = AmountExpression._([], []);

  /// 一個數字最多幾位整數、一條算式最多幾個運算。
  static const maxDigits = 12;
  static const _maxOps = 20;

  /// 輸入中的數字，可能是 `12.` 或 `12.50`，不含千分位。
  final List<String> _numbers;
  final List<AmountOp> _ops;

  /// 從帶入的文字建立，例如 Siri 說的 `120.5`。看不懂或不是正數時是空的。
  factory AmountExpression.parse(String? text) {
    final raw = text?.trim() ?? '';
    var number = raw;
    if (!_plain.hasMatch(number)) {
      final value = num.tryParse(raw);
      if (value == null || !value.isFinite) return empty;
      number = value.toString();
      if (!_plain.hasMatch(number)) return empty;
    }
    var [whole, ...rest] = number.split('.');
    whole = whole.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final fraction = rest.isEmpty ? '' : rest.first.replaceFirst(_zeros, '');
    if (whole == '0' && fraction.isEmpty) return empty;
    return AmountExpression._([
      fraction.isEmpty ? whole : '$whole.$fraction',
    ], const []);
  }

  static final _plain = RegExp(r'^\d+(\.\d+)?$');
  static final _zeros = RegExp(r'0+$');

  /// 還原 [encode] 的內容，壞掉時是空的。
  factory AmountExpression.decode(String text) {
    var out = empty;
    for (final char in text.split('')) {
      final op = AmountOp.values.where((o) => o.symbol == char).firstOrNull;
      out = op != null
          ? out.operator(op)
          : char == '.'
          ? out.dot()
          : RegExp(r'\d').hasMatch(char)
          ? out._append(char, decimals: 8)
          : empty;
    }
    return out;
  }

  String encode() => [
    for (var i = 0; i < _numbers.length; i++) ...[
      _numbers[i],
      if (i < _ops.length) _ops[i].symbol,
    ],
  ].join();

  bool get isEmpty => _numbers.isEmpty;
  bool get isNotEmpty => !isEmpty;
  bool get hasOperator => _ops.isNotEmpty;

  /// 最後面是運算符號，等著輸入下一個數字。
  bool get _waiting => _ops.length == _numbers.length;

  /// 輸入 `0`～`9` 或 `00`。
  AmountExpression digits(String digits, {required int decimals}) {
    var out = this;
    for (final digit in digits.split('')) {
      // 乘上 1.0825 這種倍數時需要比金額多的小數。
      final factor = _ops.isNotEmpty && _ops.last.scales;
      out = out._append(digit, decimals: factor && decimals > 0 ? 4 : decimals);
    }
    return out;
  }

  AmountExpression _append(String digit, {required int decimals}) {
    if (_waiting) return AmountExpression._([..._numbers, digit], _ops);
    final last = _numbers.last;
    if (last == '0') return _replaceLast(digit);
    final point = last.indexOf('.');
    final full = point < 0
        ? last.length >= maxDigits
        : last.length - point > decimals;
    return full ? this : _replaceLast('$last$digit');
  }

  /// 小數點。只有有小數的幣別才會呼叫。
  AmountExpression dot() {
    if (_waiting) return AmountExpression._([..._numbers, '0.'], _ops);
    return _numbers.last.contains('.')
        ? this
        : _replaceLast('${_numbers.last}.');
  }

  /// 加減乘除。連按兩個符號時用後面那個。
  AmountExpression operator(AmountOp op) {
    if (isEmpty) return this;
    if (_waiting) {
      return AmountExpression._(_numbers, [
        ..._ops.sublist(0, _ops.length - 1),
        op,
      ]);
    }
    if (_ops.length >= _maxOps) return this;
    final last = _numbers.last;
    final trimmed = last.endsWith('.')
        ? _replaceLast(last.substring(0, last.length - 1))
        : this;
    return AmountExpression._(trimmed._numbers, [..._ops, op]);
  }

  AmountExpression backspace() {
    if (isEmpty) return this;
    if (_waiting) {
      return AmountExpression._(_numbers, _ops.sublist(0, _ops.length - 1));
    }
    final last = _numbers.last;
    return last.length > 1
        ? _replaceLast(last.substring(0, last.length - 1))
        : AmountExpression._(_numbers.sublist(0, _numbers.length - 1), _ops);
  }

  AmountExpression _replaceLast(String number) => AmountExpression._([
    ..._numbers.sublist(0, _numbers.length - 1),
    number,
  ], _ops);

  /// 算出金額。[decimals] 是幣別的小數位數。
  AmountResult evaluate(int decimals) {
    if (isEmpty) return const AmountResult(AmountStatus.empty);
    // 每一項是加減之間的一段乘除。
    var sum = _Fraction.zero;
    var term = _Fraction.parse(_numbers.first);
    var typed = _places(_numbers.first);
    var scaled = false;
    for (var i = 1; i < _numbers.length; i++) {
      final value = _Fraction.parse(_numbers[i]);
      typed = typed > _places(_numbers[i]) ? typed : _places(_numbers[i]);
      switch (_ops[i - 1]) {
        case AmountOp.add:
          sum += term;
          term = value;
        case AmountOp.subtract:
          sum += term;
          term = -value;
        case AmountOp.multiply:
          term *= value;
          scaled = true;
        case AmountOp.divide:
          if (value.top == BigInt.zero) {
            return const AmountResult(AmountStatus.divideByZero);
          }
          term /= value;
          scaled = true;
      }
    }
    sum += term;
    final places = scaled || typed < decimals ? decimals : typed;
    final unit = BigInt.from(10).pow(places);
    final scaledTop = sum.top * unit;
    // 正數的四捨五入：加半個單位再捨去。
    final minor =
        (scaledTop * BigInt.two + sum.bottom) ~/ (sum.bottom * BigInt.two);
    if (sum.top <= BigInt.zero || minor <= BigInt.zero) {
      return const AmountResult(AmountStatus.notPositive);
    }
    if (minor >= BigInt.from(10).pow(maxDigits) * unit) {
      return const AmountResult(AmountStatus.tooBig);
    }
    final digits = minor.toString().padLeft(places + 1, '0');
    final whole = digits.substring(0, digits.length - places);
    final fraction = digits.substring(digits.length - places);
    return AmountResult(
      AmountStatus.ok,
      fraction.isEmpty || fraction == '0' * places ? whole : '$whole.$fraction',
      minor * sum.bottom != scaledTop,
    );
  }

  static int _places(String number) {
    final point = number.indexOf('.');
    return point < 0 ? 0 : number.length - point - 1;
  }

  /// 算式，數字有千分位：`1,200 + 350`。
  String get formula => [
    for (var i = 0; i < _numbers.length; i++) ...[
      group(_numbers[i]),
      if (i < _ops.length) _ops[i].symbol,
    ],
  ].join(' ');

  /// 大字要顯示的內容。只有一個數字時照輸入的樣子，才看得到剛打的小數點。
  String display(int decimals) {
    if (isEmpty) return '0';
    if (_ops.isEmpty) return group(_numbers.first);
    final result = evaluate(decimals);
    if (!result.ok) return '0';
    return group(result.text);
  }

  /// 加千分位，小數部分不動。
  @visibleForTesting
  static String group(String number) {
    final point = number.indexOf('.');
    final whole = point < 0 ? number : number.substring(0, point);
    final grouped = whole.replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'),
      (match) => '${match[1]},',
    );
    return point < 0 ? grouped : '$grouped${number.substring(point)}';
  }
}

class _Fraction {
  const _Fraction(this.top, this.bottom);

  static final zero = _Fraction(BigInt.zero, BigInt.one);

  /// 分母永遠是正數。
  final BigInt top;
  final BigInt bottom;

  factory _Fraction.parse(String number) {
    final places = AmountExpression._places(number);
    return _Fraction(
      BigInt.parse(number.replaceAll('.', '')),
      BigInt.from(10).pow(places),
    )._reduced();
  }

  _Fraction _reduced() {
    final common = top.gcd(bottom);
    return common <= BigInt.one
        ? this
        : _Fraction(top ~/ common, bottom ~/ common);
  }

  _Fraction operator +(_Fraction other) => _Fraction(
    top * other.bottom + other.top * bottom,
    bottom * other.bottom,
  )._reduced();

  _Fraction operator -() => _Fraction(-top, bottom);

  _Fraction operator *(_Fraction other) =>
      _Fraction(top * other.top, bottom * other.bottom)._reduced();

  /// 除數不會是負的，所以分母仍是正數。
  _Fraction operator /(_Fraction other) =>
      _Fraction(top * other.bottom, bottom * other.top)._reduced();
}
