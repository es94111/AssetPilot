import 'package:flutter/foundation.dart';

import '../add/add_types.dart';
import '../add/amount_expression.dart';
import '../add/amount_input.dart';

/// 用數字鍵盤輸入的一格，例如股數、價格。
class NumberInput extends ChangeNotifier with AmountInput {
  NumberInput({this._decimals = 0});

  int _decimals;

  @override
  int get decimals => _decimals;

  /// 換成別檔股票時小數位數可能不同，打好的內容留著。
  set decimals(int value) {
    if (value == _decimals) return;
    _decimals = value;
    changed();
  }

  bool get isEmpty => amount.isEmpty;

  /// 大於 0 的數字，其餘是 null。
  num? get value => result.ok ? result.value : null;

  /// 可以是 0 的數字，例如手續費。空白或算式不對時是 null。
  num? get valueOrZero =>
      result.status == AmountStatus.notPositive && !amount.hasOperator
      ? 0
      : value;

  /// 帶入數字。之後直接打數字會整個換掉。
  void fill(num? number) {
    clearAmount();
    if (number == null) return;
    if (number != 0) return setAmount('$number');
    typeDigits('0');
    amountSelected = true;
    changed();
  }

  /// 內容有沒有打錯，不包括空白。
  bool get broken => amount.isNotEmpty && valueOrZero == null;

  void fail() {
    problem = AddProblem.amount;
    changed();
  }
}
