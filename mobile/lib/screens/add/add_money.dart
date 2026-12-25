import '../../account_order.dart';
import '../../models.dart';
import 'add_habits.dart';
import 'add_types.dart';
import 'amount_expression.dart';
import 'amount_input.dart';

/// 帳戶、幣別、匯率與手續費。
///
/// 已經有金額時，幣別就是那個數字的一部分：28,000 日圓不能自己變成 28,000 台幣。
/// 會改到幣別的只有下面這些，其他地方不要直接改 [currency]：
///
/// | 路徑 | 有金額時 |
/// | --- | --- |
/// | 打開時的預設帳戶、使用習慣到了、帳戶被停用或刪除（[placeAccount]） | 不變，改挑同幣別的帳戶 |
/// | 支出、收入、轉帳互換（[setType]） | 不變；轉出帳戶改挑同幣別的，沒有就請使用者選 |
/// | 分類記住的帳戶（[suggestAccount]） | 不變，只在同幣別的帳戶之間換 |
/// | 使用者選帳戶、轉帳對調（[pickAccount]、[swapAccounts]） | 跟著帳戶換，並說出來（[takeCurrencyChange]） |
/// | 使用者選幣別（[setCurrency]） | 換成選的 |
/// | 打開時帶入指定的帳戶（Siri、捷徑） | 用那個帳戶的幣別，還沒有人看過別的幣別 |
/// | 編輯、通知草稿、再記一筆、接續上次 | 用那一筆的幣別 |
mixin AddMoney on AmountInput {
  AddMode get mode;
  Txn? get existing;

  /// expense、income、transfer。
  String type = 'expense';
  String currency = 'TWD';
  String fxRate = '';
  String fxFee = '';
  String? categoryId;
  String? accountId;
  String? toAccountId;
  List<Account> accounts = [];
  AddHabits habits = const AddHabits();

  /// 使用者自己選過帳戶，就不再跟著分類換。
  bool accountChosen = false;

  /// 幣別已經確定，不是還沒讀到帳戶以前的暫定值。
  bool currencySettled = false;

  /// 使用者自己選過幣別。
  bool currencyChosen = false;

  /// 帳戶、幣別換過幾次，畫面用它來亮一下提醒。
  int accountSwitches = 0;
  int currencySwitches = 0;

  /// 有金額時幣別換過了，這是換之前的內容。
  _Place? _changedFrom;

  /// 切到轉帳以前的帳戶與幣別，切回來時還原。
  _Place? _beforeTransfer;
  bool _transferTouched = false;

  bool get isTransfer => type == 'transfer';
  bool get isEdit => existing != null;

  /// 編輯轉帳時只能改金額、日期與備註，帳戶要刪掉重轉。
  bool get accountsLocked => isEdit && isTransfer;

  @override
  int get decimals => currencyDecimals(currency);

  Account? accountById(String? id) =>
      accounts.where((a) => a.id == id).firstOrNull;
  Account? get account => accountById(accountId);
  Account? get toAccount => accountById(toAccountId);

  bool get foreign => !isTransfer && currency != 'TWD' && currency.isNotEmpty;

  /// 外幣刷信用卡、而且那張卡有海外手續費率時，系統會加手續費。
  bool get _cardFee {
    final a = account;
    return type == 'expense' &&
        a != null &&
        a.category == 'credit_card' &&
        currency != 'TWD' &&
        a.overseasFeeRate > 0;
  }

  /// 編輯的這筆原本就有手續費，帳戶與幣別也沒有換。
  bool get _oldFee {
    final e = existing;
    return e != null &&
        e.fxFee > 0 &&
        type == 'expense' &&
        accountId == e.accountId &&
        currency == (e.currency.isEmpty ? 'TWD' : e.currency);
  }

  bool get feeApplies => _cardFee || _oldFee;

  /// 停用的信用卡不能再新增消費；原本就記在那張卡的可以留著。
  bool usable(Account a) =>
      type != 'expense' ||
      a.category != 'credit_card' ||
      a.isActive ||
      (a.id == existing?.accountId && existing?.type == 'expense');

  /// 可以選的帳戶，常用的在前面、證券放最後。
  List<Account> get choices =>
      orderAccounts(accounts.where(usable), habits.accountUses);

  /// 程式自動挑帳戶。[like] 是希望的幣別，通常是原本那個帳戶的。
  void placeAccount({String? like}) {
    Account? best(bool Function(Account a) fits) {
      final list = choices.where(fits);
      return list.where((a) => a.id == habits.lastAccountId).firstOrNull ??
          list.firstOrNull;
    }

    Account? of(String code) => best((a) => a.currency == code);
    if (amount.isEmpty && !currencySettled) {
      final next = best((_) => true);
      accountId = next?.id;
      if (next != null) _follow(next);
      return;
    }
    if (isTransfer) {
      // 轉帳的金額一定是轉出帳戶的幣別，沒有同幣別的就請使用者選。
      accountId = of(currency)?.id;
      return;
    }
    final same = (like == null ? null : of(like)) ?? of(currency);
    final next = same ?? best((_) => true);
    accountId = next?.id;
    // 讀到帳戶以前就先打了金額，暫定的台幣一個帳戶都沒有：跟著帳戶並說出來。
    final free = amount.isEmpty ? !currencyChosen : !currencySettled;
    if (same == null && next != null && free) _follow(next);
  }

  /// 幣別跟著帳戶，並清掉手動匯率與手續費。
  void _follow(Account next) {
    _become(next.currency);
    fxRate = '';
  }

  void _become(String code) {
    if (code == currency) return;
    if (amount.isNotEmpty) {
      _changedFrom ??= _place;
      currencySwitches++;
    }
    currency = code;
    fxFee = '';
  }

  _Place get _place => (
    account: accountId,
    to: toAccountId,
    currency: currency,
    rate: fxRate,
    fee: fxFee,
  );

  /// 有金額時幣別換過的話，回傳原本的幣別一次，讓畫面說出來。
  String? takeCurrencyChange() {
    final from = _changedFrom;
    if (from == null || _told) return null;
    _told = true;
    return from.currency == currency ? null : from.currency;
  }

  /// 說過的那次換幣別還可以改回去。
  bool get currencyUndoable => _changedFrom != null;

  bool _told = false;

  /// 使用者說幣別不該跟著換。轉帳的幣別就是帳戶的，所以連帳戶一起還原。
  void undoCurrencyChange() {
    final from = _changedFrom;
    if (from == null) return;
    if (isTransfer) {
      accountId = from.account;
      toAccountId = from.to;
    }
    currency = from.currency;
    fxRate = '';
    fxFee = '';
    _forgetChange();
    changed();
  }

  void _forgetChange() {
    _changedFrom = null;
    _told = false;
  }

  /// 切換類型時帳戶與幣別要怎麼辦。[type] 還沒有改。
  void switchType(String value) {
    _forgetChange();
    final leaving = isTransfer;
    final before = account?.currency;
    type = value;
    if (value == 'transfer') {
      _beforeTransfer = _place;
      _transferTouched = false;
      final from = account;
      if (amount.isEmpty) {
        if (from != null) _follow(from);
      } else if (from?.currency != currency) {
        placeAccount();
        if (accountId != null) accountSwitches++;
      }
      if (toAccountId == accountId) toAccountId = null;
    } else if (leaving) {
      _leaveTransfer();
    }
    final now = account;
    if (now != null && usable(now)) return;
    // 停用的信用卡可以收退款，切回支出時就要換掉。
    accountId = null;
    accountChosen = false;
    placeAccount(like: now?.currency ?? before);
    if (accountId != null) accountSwitches++;
  }

  void _leaveTransfer() {
    final before = _beforeTransfer;
    _beforeTransfer = null;
    fxRate = '';
    fxFee = '';
    if (before != null && !_transferTouched) {
      accountId = before.account;
      if (amount.isEmpty || currency == before.currency) {
        currency = before.currency;
        fxRate = before.rate;
        fxFee = before.fee;
      }
    } else if (amount.isEmpty) {
      final from = account;
      if (from != null) _follow(from);
    }
  }

  /// 換成這個分類上次用的帳戶；沒有紀錄時回到預設，點錯分類再改才不會留在別的帳戶。
  ///
  /// 幣別不同時不換，否則同一個數字會從台幣變成日圓。
  void suggestAccount(String id) {
    final current = account;
    if (current == null || fxRate.isNotEmpty || fxFee.isNotEmpty) return;
    final list = choices.where((a) => a.currency == current.currency);
    Account? find(String? id) => list.where((a) => a.id == id).firstOrNull;
    final next =
        find(habits.accountOf(id)) ??
        find(habits.lastAccountId) ??
        list.firstOrNull;
    if (next == null || next.id == accountId) return;
    accountId = next.id;
    accountSwitches++;
  }

  /// 使用者自己選帳戶。
  void pickAccount(String id) {
    _forgetChange();
    final next = accountById(id);
    // 通知帶來的幣別是實際付款的幣別，不跟著帳戶換。
    if (next != null && mode != AddMode.notification) _follow(next);
    // 手續費是那張卡的，換了就重新算。
    if (id != accountId) fxFee = '';
    accountId = id;
    accountChosen = true;
    _transferTouched = true;
    if (toAccountId == id) toAccountId = null;
    problem = null;
    changed();
  }

  void pickToAccount(String id) {
    toAccountId = id;
    problem = null;
    changed();
  }

  void swapAccounts() {
    if (accountsLocked) return;
    _forgetChange();
    final next = toAccount;
    if (next != null) _follow(next);
    final from = accountId;
    accountId = toAccountId;
    toAccountId = from;
    accountChosen = true;
    _transferTouched = true;
    problem = null;
    changed();
  }

  /// 使用者自己選幣別。
  void setCurrency(String value) {
    currencySettled = currencyChosen = true;
    if (value == currency) return;
    currency = value;
    fxRate = '';
    fxFee = '';
    _forgetChange();
    changed(AddProblem.currency);
  }

  void setRate(String rate, String fee) {
    fxRate = rate.trim();
    fxFee = fee.trim();
    changed(AddProblem.rate);
  }

  void clearMoney() {
    amount = AmountExpression.empty;
    amountSelected = false;
    fxRate = '';
    fxFee = '';
    _beforeTransfer = null;
    _forgetChange();
  }
}

typedef _Place = ({
  String? account,
  String? to,
  String currency,
  String rate,
  String fee,
});
