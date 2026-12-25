import 'package:flutter/foundation.dart' show ChangeNotifier;

import 'add_types.dart';
import 'amount_expression.dart';

/// 金額的輸入，給鍵盤與掃收據用。
mixin AmountInput on ChangeNotifier {
  AmountExpression amount = AmountExpression.empty;

  /// 帶入的金額像被選取的文字：直接打數字會整個換掉，不會接在後面變成 10 倍。
  bool amountSelected = false;

  /// 按存好時缺了什麼，改了對應的內容就消失。
  AddProblem? problem;

  /// 目前幣別的小數位數。
  int get decimals;

  AmountResult get result => amount.evaluate(decimals);

  /// 內容變了。[solved] 是這次可能解決的問題。
  void changed([AddProblem? solved]) {
    if (solved != null && problem == solved) problem = null;
    notifyListeners();
  }

  void typeDigits(String digits) {
    amount = (amountSelected ? AmountExpression.empty : amount).digits(
      digits,
      decimals: decimals,
    );
    amountSelected = false;
    changed(AddProblem.amount);
  }

  void typeDot() {
    if (decimals == 0) return;
    amount = (amountSelected ? AmountExpression.empty : amount).dot();
    amountSelected = false;
    changed(AddProblem.amount);
  }

  void typeOperator(AmountOp op) {
    amount = amount.operator(op);
    amountSelected = false;
    changed(AddProblem.amount);
  }

  void backspace() {
    amount = amount.backspace();
    amountSelected = false;
    changed();
  }

  void clearAmount() {
    amount = AmountExpression.empty;
    amountSelected = false;
    changed();
  }

  void setAmount(String text) {
    amount = AmountExpression.parse(text);
    amountSelected = amount.isNotEmpty;
    changed(AddProblem.amount);
  }
}
