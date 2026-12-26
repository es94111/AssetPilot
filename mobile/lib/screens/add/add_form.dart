import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../../platform/notification_capture.dart';
import 'add_habits.dart';
import 'add_money.dart';
import 'amount_input.dart';
import 'ledger_pin.dart';
import 'add_prefill.dart';
import 'add_types.dart';
import 'amount_expression.dart';

export 'add_body.dart';
export 'add_types.dart';

/// 記一筆的內容與規則。不碰畫面，也不送出（送出在 `add_saver.dart`）。
class AddForm extends ChangeNotifier with AmountInput, AddMoney {
  AddForm({
    this.existing,
    this.notification,
    Txn? copyOf,
    this.prefill = const AddPrefill(),
  }) : assert(existing == null || notification == null) {
    if (existing case final Txn e) {
      _fillFrom(e);
    } else if (notification case final NotificationDraft draft) {
      _fillFromNotification(draft);
    } else if (copyOf != null) {
      _fillFromCopy(copyOf);
    } else {
      final wanted = prefill.type;
      if (const ['expense', 'income', 'transfer'].contains(wanted)) {
        type = wanted!;
      } else if (prefill.shortcut?.trim().isNotEmpty == true) {
        type = 'expense';
      }
      amount = AmountExpression.parse(prefill.amount);
      if (prefill.date case final day? when day != today) pickedDate = day;
    }
    amountSelected = amount.isNotEmpty;
  }

  /// 這一筆屬於哪本帳，打開時就決定。
  final LedgerPin pin = LedgerPin();

  /// 正在編輯的那一筆。別的裝置改過、使用者要看最新的時會換掉。
  @override
  Txn? existing;

  /// 編輯時看到的版本，伺服器用它判斷有沒有被別人改過。0 是不知道。
  num version = 0;
  final NotificationDraft? notification;
  final AddPrefill prefill;

  @override
  AddMode get mode => existing != null
      ? AddMode.edit
      : notification != null
      ? AddMode.notification
      : AddMode.create;

  /// 使用者選的日期。null 是「今天」，存的時候才決定是哪一天。
  DateTime? pickedDate;
  String note = '';
  bool excludeFromStats = false;
  final Set<String> tagIds = {};
  bool tagsChanged = false;

  /// 這次新選的照片路徑。
  final List<String> photos = [];

  List<Category> categories = [];
  List<TxnTag> tags = [];
  bool ready = false;

  AddArrangement arrangement = const AddArrangement();

  /// 依店名或備註建議的分類，排在最前面。見 `add_suggestions.dart`。
  /// 已經刪掉的、不是這個類型的不能選，略過。
  List<String> get suggested => [
    for (final id in _suggested)
      if (selectable.any((c) => c.id == id)) id,
  ];
  List<String> _suggested = const [];

  Category? categoryById(String? id) =>
      categories.where((c) => c.id == id).firstOrNull;

  Category? get category => categoryById(categoryId);

  DateTime get date => pickedDate ?? today;

  /// 這本帳的今天。App 換到別的帳本後，時區可能不同，就沿用離開時的。
  DateTime get today =>
      pin.current ? _lastToday = LedgerClock.today() : _lastToday;
  DateTime _lastToday = LedgerClock.today();

  /// 通知沒有帶日期時，要使用者選過才能入帳。
  bool get dateMissing => mode == AddMode.notification && pickedDate == null;

  List<Category> get selectable =>
      categories.where((c) => c.type == type && !c.isParent).toList();

  /// 有值得留到下次的內容。
  bool get hasContent =>
      amount.isNotEmpty ||
      note.trim().isNotEmpty ||
      photos.isNotEmpty ||
      tagIds.isNotEmpty;

  void _fillFrom(Txn e) {
    type = e.type.startsWith('transfer') ? 'transfer' : e.type;
    // 外幣交易編輯的是原幣金額，台幣交易兩個相同。
    amount = AmountExpression.parse('${e.originalAmount}');
    note = e.note;
    categoryId = e.categoryId.isEmpty ? null : e.categoryId;
    accountId = e.accountId.isEmpty ? null : e.accountId;
    toAccountId = e.toAccountId.isEmpty ? null : e.toAccountId;
    pickedDate = DateTime.tryParse(e.date);
    excludeFromStats = e.excludeFromStats;
    currency = e.currency.isEmpty ? 'TWD' : e.currency;
    // 帶入原本的匯率，存檔時才不會被系統匯率蓋掉；1 代表沒有指定。
    final rate = num.tryParse(e.fxRate) ?? 1;
    if (currency != 'TWD' && rate > 0 && rate != 1) fxRate = e.fxRate;
    // 手續費沒有動過就原樣送回去。
    if (e.fxFee > 0) fxFee = _plain(e.fxFee);
    tagIds.addAll([for (final tag in e.tags) tag.id]);
    accountChosen = true;
    currencySettled = true;
    version = e.updatedAt;
  }

  static String _plain(num value) =>
      value == value.roundToDouble() ? '${value.round()}' : '$value';

  /// 改看最新的內容，剛才改的不要了。新選的照片留著。
  void reload(Txn latest) {
    existing = latest;
    fxRate = '';
    fxFee = '';
    tagIds.clear();
    tagsChanged = false;
    _fillFrom(latest);
    amountSelected = amount.isNotEmpty;
    problem = null;
    _arrange();
    notifyListeners();
  }

  /// 再記一筆：內容相同，日期是今天，匯率與手續費照今天重新算。
  void _fillFromCopy(Txn e) {
    _fillFrom(e);
    pickedDate = null;
    fxRate = '';
    fxFee = '';
    version = 0;
    // 停用的標籤只能留在原本那筆。
    tagIds.retainAll([
      for (final tag in e.tags)
        if (tag.isActive) tag.id,
    ]);
    if (e.type == 'transfer_in') {
      final from = toAccountId;
      toAccountId = accountId;
      accountId = from;
    }
  }

  void _fillFromNotification(NotificationDraft draft) {
    final edits = draft.edits;
    String? read(String key) => edits?[key] as String?;
    amount = AmountExpression.parse(read('amount') ?? draft.amount);
    currency = (read('currency') ?? draft.currency ?? '').toUpperCase();
    note = read('note') ?? draft.merchant ?? '';
    pickedDate = DateTime.tryParse(
      (edits == null ? draft.date : read('date')) ?? '',
    );
    accountId = read('accountId');
    categoryId = read('categoryId');
    fxRate = read('fxRate') ?? '';
    fxFee = read('fxFee') ?? '';
    excludeFromStats = edits?['excludeFromStats'] == true;
    accountChosen = true;
    currencySettled = true;
  }

  // ── 讀到資料 ───────────────────────────────────────────────

  /// 帳戶與分類到了。第一次會決定預設帳戶並套用帶入的名稱。
  void setData(List<Account> accounts, List<Category> categories) {
    final first = !ready;
    this.accounts = accounts;
    this.categories = categories;
    ready = true;
    if (mode == AddMode.create) {
      if (first) _applyAccountName();
      final now = account;
      if (now == null || !usable(now)) placeAccount(like: now?.currency);
      if (accountId != null) currencySettled = true;
      if (first) _applyCategoryName();
      if (toAccount == null) toAccountId = null;
      if (category == null) categoryId = null;
    } else if (mode == AddMode.notification && account == null) {
      accountId = null;
    }
    if (mode == AddMode.notification && category == null) categoryId = null;
    _arrange();
    notifyListeners();
  }

  void _applyAccountName() {
    final wanted = prefill.account?.trim() ?? '';
    // 找不到同名的帳戶時維持預設，由使用者自己選。
    final match = wanted.isEmpty
        ? null
        : accounts.where((a) => a.name.trim() == wanted).firstOrNull;
    if (match != null && usable(match)) {
      accountId = match.id;
      currency = match.currency;
      accountChosen = true;
      currencySettled = true;
    }
  }

  void _applyCategoryName() {
    final now = LedgerClock.now();
    final named =
        categoryForName(prefill.category, categories, type) ??
        (type == 'expense'
            ? categoryForShortcut(prefill.shortcut, categories, now.hour)
            : null);
    if (named != null && !named.isParent) pickCategory(named.id);
  }

  /// 使用習慣到了。[keepOrder] 或已經開始輸入時不重排，避免按到別的分類。
  void setHabits(AddHabits value, {bool keepOrder = false}) {
    habits = value;
    if (keepOrder || !ready) return;
    if (mode == AddMode.create) {
      if (amount.isNotEmpty || categoryId != null) return;
      if (!accountChosen) {
        // 還沒有人看過或選過幣別，可以跟著最近用的帳戶。
        currencySettled = currencyChosen;
        placeAccount();
        currencySettled = true;
      }
    }
    _arrange();
    notifyListeners();
  }

  void _arrange() =>
      arrangement = habits.arrange(type, categories, LedgerClock.now());

  // ── 使用者的操作 ────────────────────────────────────────────

  void setType(String value) {
    if (value == type) return;
    switchType(value);
    categoryId = null;
    problem = null;
    _arrange();
    notifyListeners();
  }

  void pickCategory(String id) {
    categoryId = id;
    if (mode == AddMode.create && !accountChosen) suggestAccount(id);
    changed(AddProblem.category);
  }

  /// 選到今天時不固定日期，過了午夜才存仍然是今天。編輯與通知的日期一律固定。
  void setDate(DateTime value) {
    final open = value == today && mode == AddMode.create;
    pickedDate = open ? null : value;
    changed(AddProblem.date);
  }

  void setNote(String value) {
    note = value.trim();
    notifyListeners();
  }

  void setSuggested(List<String> ids) {
    if (ids.isEmpty && _suggested.isEmpty) return;
    _suggested = ids;
    notifyListeners();
  }

  void setExcluded(bool value) {
    excludeFromStats = value;
    notifyListeners();
  }

  void setTags(Iterable<String> ids) {
    tagIds
      ..clear()
      ..addAll(ids);
    tagsChanged = true;
    notifyListeners();
  }

  void removeTag(String id) => setTags([
    for (final tag in tagIds)
      if (tag != id) tag,
  ]);

  void addPhotos(Iterable<String> paths) {
    photos.addAll(paths);
    notifyListeners();
  }

  void removePhoto(String path) {
    photos.remove(path);
    notifyListeners();
  }

  void touch() => notifyListeners();

  /// 連續記帳：只清掉金額、分類與備註這些每筆不同的內容，日期、帳戶與幣別留著。
  void clearForNext() {
    clearMoney();
    categoryId = null;
    note = '';
    photos.clear();
    tagIds.clear();
    excludeFromStats = false;
    problem = null;
    notifyListeners();
  }

  /// 提示與報讀用的名稱：分類，沒有時用類型。
  String get title =>
      category?.name ??
      trKey(switch (type) {
        'income' => 'dashboardOverviewIncome',
        'transfer' => 'featuresTransactionsTransfer',
        _ => 'dashboardOverviewExpense',
      });

  // ── 沒存就關閉 ──────────────────────────────────────────────

  Map<String, dynamic> toJson() => {
    'type': type,
    'amount': amount.encode(),
    'currency': currency,
    'fxRate': fxRate,
    'fxFee': fxFee,
    // 隔天才接續時，那筆消費仍然是當天的。
    'date': LedgerDate.ymd(date),
    'categoryId': categoryId,
    'categoryName': category?.name,
    'accountId': accountId,
    'toAccountId': toAccountId,
    'note': note,
    'excludeFromStats': excludeFromStats,
    'tagIds': [...tagIds],
    'photos': [...photos],
  };

  void restore(Map<String, dynamic> json) {
    String? id(String key) => json[key] as String?;
    type = '${json['type']}';
    amount = AmountExpression.decode('${json['amount']}');
    amountSelected = false;
    currency = '${json['currency']}';
    currencySettled = true;
    fxRate = '${json['fxRate']}';
    fxFee = '${json['fxFee']}';
    note = '${json['note']}';
    excludeFromStats = json['excludeFromStats'] == true;
    final day = DateTime.tryParse('${json['date']}');
    if (day != null) setDate(day);
    tagIds
      ..clear()
      ..addAll((json['tagIds'] as List).cast<String>());
    photos
      ..clear()
      ..addAll((json['photos'] as List).cast<String>());
    categoryId = categoryById(id('categoryId'))?.id;
    toAccountId = accountById(id('toAccountId'))?.id;
    final saved = accountById(id('accountId'));
    accountId = saved != null && usable(saved) ? saved.id : null;
    accountChosen = accountId != null;
    problem = null;
    _arrange();
    notifyListeners();
  }
}
