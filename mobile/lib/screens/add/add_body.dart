import '../../ledger_clock.dart';
import 'add_form.dart';

/// 送出前的檢查，以及要送給伺服器的內容。
extension AddBody on AddForm {
  /// 照畫面由上到下檢查，回傳第一個問題並記在 [problem]。
  AddProblem? check() {
    problem = _firstProblem();
    touch();
    return problem;
  }

  AddProblem? _firstProblem() {
    if (!result.ok) return AddProblem.amount;
    if (accountsLocked) return null;
    if (isTransfer) {
      // 金額的幣別一定要和轉出帳戶相同。
      if (account?.currency != currency) return AddProblem.account;
      if (toAccount == null) return AddProblem.toAccount;
      if (accountId == toAccountId) return AddProblem.sameAccount;
      return account!.currency == toAccount!.currency
          ? null
          : AddProblem.crossCurrency;
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) return AddProblem.currency;
    if (foreign && !validRate(fxRate) || feeApplies && !validFee(fxFee)) {
      return AddProblem.rate;
    }
    if (dateMissing) return AddProblem.date;
    if (!selectable.any((c) => c.id == categoryId)) return AddProblem.category;
    if (account == null || !usable(account!)) return AddProblem.account;
    return null;
  }

  /// 要送出的內容，不含識別碼。
  Map<String, dynamic> body() {
    final amount = result.value;
    final day = LedgerDate.ymd(date);
    if (isTransfer && !isEdit) {
      return {
        'fromAccountId': accountId,
        'toAccountId': toAccountId,
        'amount': amount,
        'date': day,
        'note': note.trim(),
      };
    }
    return {
      'type': isTransfer ? existing!.type : type,
      'amount': amount,
      'currency': currency,
      'date': day,
      'categoryId': isTransfer ? null : categoryId,
      'accountId': accountId,
      'note': note.trim(),
      'excludeFromStats': excludeFromStats,
      // 編輯時沒有動過標籤就不送，讀不到標籤也不會把原本的清掉。
      if (!isTransfer && (!isEdit || tagsChanged)) 'tagIds': [...tagIds],
      // 外幣的金額就是原幣金額，沒有填匯率時由伺服器套用系統匯率。
      if (currency != 'TWD') ...{
        'originalAmount': amount,
        if (!isTransfer && fxRate.isNotEmpty) 'fxRate': num.parse(fxRate),
      },
      if (feeApplies && fxFee.isNotEmpty)
        'fxFee': num.parse(fxFee)
      // 把原本的手續費清空是要照費率重新計算；沒有送時伺服器會保留原本的。
      else if (feeApplies && (existing?.fxFee ?? 0) > 0)
        'fxFee': null,
      // 別的裝置改過時伺服器會拒絕，才不會蓋掉。
      if (version > 0) 'expectedUpdatedAt': version,
    };
  }
}

/// 匯率可以留空，填了就要大於 0。
bool validRate(String text) {
  if (text.isEmpty) return true;
  final rate = num.tryParse(text);
  return rate != null && rate.isFinite && rate > 0;
}

/// 手續費可以留空，填了就要是 0 以上。
bool validFee(String text) {
  if (text.isEmpty) return true;
  final fee = num.tryParse(text);
  return fee != null && fee.isFinite && fee >= 0;
}
