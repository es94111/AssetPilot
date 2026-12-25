import 'package:assetpilot/screens/add/amount_expression.dart';
import 'package:flutter_test/flutter_test.dart';

/// 依序按鍵，`.` 是小數點。
AmountExpression keys(String text, {int decimals = 0}) {
  var out = AmountExpression.empty;
  const ops = {
    '+': AmountOp.add,
    '-': AmountOp.subtract,
    '*': AmountOp.multiply,
    '/': AmountOp.divide,
  };
  for (final key in text.split('')) {
    out = ops[key] != null
        ? out.operator(ops[key]!)
        : key == '.'
        ? out.dot()
        : out.digits(key, decimals: decimals);
  }
  return out;
}

void main() {
  void check(String input, int decimals, String expected, {num? value}) {
    test('$input（小數 $decimals 位）是 $expected', () {
      final result = keys(input, decimals: decimals).evaluate(decimals);
      expect(result.status, AmountStatus.ok);
      expect(result.text, expected);
      if (value != null) expect(result.value, value);
    });
  }

  group('沒有浮點誤差', () {
    check('0.1+0.2', 2, '0.30', value: .3);
    check('1.1*3', 2, '3.30', value: 3.3);
    check('100/3', 0, '33', value: 33);
    check('100/3', 2, '33.33', value: 33.33);
    check('100/3*3', 0, '100', value: 100);
    check('100/3+100/3', 0, '67');
    check('5/2', 0, '3');
    check('1.005*100', 2, '100', value: 100);
  });

  group('先乘除後加減', () {
    check('2+3*4', 0, '14');
    check('100-20/4', 0, '95');
    check('85+35', 0, '120');
    check('85+', 0, '85');
    check('85+*2', 0, '170');
  });

  test('不合理的算式不能存', () {
    AmountStatus status(String text) => keys(text).evaluate(0).status;
    expect(status(''), AmountStatus.empty);
    expect(status('0'), AmountStatus.notPositive);
    expect(status('5-9'), AmountStatus.notPositive);
    expect(status('1/3'), AmountStatus.notPositive);
    expect(status('5/0'), AmountStatus.divideByZero);
    expect(status('999999999999*9'), AmountStatus.tooBig);
  });

  test('即時加千分位，九位數也完整', () {
    expect(keys('987654321').display(0), '987,654,321');
    expect(keys('1200+350').formula, '1,200 + 350');
    expect(keys('1234.5', decimals: 2).display(2), '1,234.5');
    expect(keys('12.', decimals: 2).display(2), '12.');
  });

  test('位數有上限，前面的零不留', () {
    expect(keys('1234567890123').display(0), '123,456,789,012');
    expect(keys('0012').display(0), '12');
    expect(keys('1.239', decimals: 2).display(2), '1.23');
  });

  test('退格一次刪一個，運算符號也是', () {
    final all = keys('12+3');
    expect(all.backspace().formula, '12 +');
    expect(all.backspace().backspace().formula, '12');
    expect(keys('1').backspace().isEmpty, isTrue);
  });

  test('帶入的文字：不是正數就留空', () {
    String? read(String? text) {
      final value = AmountExpression.parse(text);
      return value.isEmpty ? null : value.evaluate(2).text;
    }

    expect(read('120'), '120');
    expect(read('120.0'), '120');
    expect(read('1234.56'), '1234.56');
    expect(read('0'), isNull);
    expect(read('-5'), isNull);
    expect(read('一百'), isNull);
    expect(read(null), isNull);
  });

  test('台幣交易原本有小數時，沒有改金額就照原樣', () {
    final old = AmountExpression.parse('1234.56').evaluate(0);
    expect(old.value, 1234.56);
    expect(old.rounded, isFalse);
  });

  test('留著的算式可以原樣還原', () {
    final all = keys('1200.5+3*4-', decimals: 2);
    expect(AmountExpression.decode(all.encode()).formula, all.formula);
  });
}
