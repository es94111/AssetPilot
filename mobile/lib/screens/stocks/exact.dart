import 'package:flutter/foundation.dart' show immutable;

/// 沒有誤差的小數。手續費、稅與成本都用它算，浮點數在剛好整數的邊界會差 1 元。
@immutable
class Exact implements Comparable<Exact> {
  const Exact._(this._digits, this._places);

  factory Exact.of(num value) => tryParse('$value') ?? zero;

  static final zero = Exact._(BigInt.zero, 0);
  static final hundred = Exact._(BigInt.from(100), 0);
  static final _pattern = RegExp(r'^([+-]?)(\d+)(?:\.(\d*))?(?:e([+-]?\d+))?$');

  /// 認得 `12.5`、`1e-7`；看不懂時是 null。
  static Exact? tryParse(String text) {
    final match = _pattern.firstMatch(text.trim().toLowerCase());
    if (match == null) return null;
    final fraction = match[3] ?? '';
    var digits = BigInt.parse('${match[2]}$fraction');
    if (match[1] == '-') digits = -digits;
    final places = fraction.length - int.parse(match[4] ?? '0');
    if (places >= 0) return Exact._(digits, places);
    return Exact._(digits * _ten(-places), 0);
  }

  /// 除法留的小數位數，和伺服器的有效位數相比綽綽有餘。
  static const _quotient = 30;

  static BigInt _ten(int power) => BigInt.from(10).pow(power);

  final BigInt _digits;
  final int _places;

  BigInt _at(int places) => _digits * _ten(places - _places);

  static int _wider(Exact a, Exact b) =>
      a._places > b._places ? a._places : b._places;

  Exact operator +(Exact other) {
    final places = _wider(this, other);
    return Exact._(_at(places) + other._at(places), places);
  }

  Exact operator -(Exact other) => this + -other;
  Exact operator -() => Exact._(-_digits, _places);
  Exact operator *(Exact other) =>
      Exact._(_digits * other._digits, _places + other._places);

  /// [other] 不能是 0。
  Exact operator /(Exact other) => Exact._(
    _digits * _ten(_quotient + other._places) ~/ other._digits,
    _quotient + _places,
  );

  bool get isZero => _digits == BigInt.zero;
  bool get isPositive => _digits > BigInt.zero;
  bool get isNegative => _digits.isNegative;

  /// 無條件捨去到整數，只用在不是負數的時候。
  Exact get floor => Exact._(_digits ~/ _ten(_places), 0);

  Exact min(Exact other) => this < other ? this : other;
  Exact max(Exact other) => this < other ? other : this;

  @override
  int compareTo(Exact other) {
    final places = _wider(this, other);
    return _at(places).compareTo(other._at(places));
  }

  bool operator <(Exact other) => compareTo(other) < 0;
  bool operator >(Exact other) => compareTo(other) > 0;
  bool operator <=(Exact other) => compareTo(other) <= 0;
  bool operator >=(Exact other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) => other is Exact && compareTo(other) == 0;

  @override
  int get hashCode => toString().hashCode;

  num toNum() => num.parse(toString());

  /// 十進位文字，後面多餘的 0 拿掉。
  @override
  String toString() {
    final text = _digits.abs().toString().padLeft(_places + 1, '0');
    final cut = text.length - _places;
    final fraction = text.substring(cut).replaceFirst(RegExp(r'0+$'), '');
    return [
      if (_digits.isNegative) '-',
      text.substring(0, cut),
      if (fraction.isNotEmpty) '.$fraction',
    ].join();
  }
}
