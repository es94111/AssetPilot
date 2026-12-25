import '../../api_client.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import 'add_form.dart';
import 'add_habits.dart';
import 'ledger_pin.dart';
import 'save_result.dart';
import 'saved_message.dart';

/// 讀取記一筆需要的資料。帳戶與分類一到就能用，其餘都在背後補上，不擋輸入。
class AddLoader {
  AddLoader(this.form);

  final AddForm form;

  /// 今天已經花掉的，讀到以前是 null。
  num? todayExpense;

  /// 已經又記了一筆。之後才讀到的清單不知道有沒有包含它，合計就不能用。
  bool spent = false;

  /// 剛記好或剛復原的一筆算進今天的支出。
  void count(PostedRecord record, {bool undone = false}) {
    spent = true;
    final today = todayExpense;
    if (today == null || !countsToday(record)) return;
    final twd = record.twd;
    todayExpense = twd == null ? null : today + (undone ? -twd : twd);
  }

  /// 系統匯率，換算「約 NT$」用。
  Map<String, num> rates = const {};
  List<Map<String, dynamic>> uploaded = [];

  /// 備註用過的店名與它的分類，只留在記憶體。
  Map<String, String> shops = const {};

  /// 上次讀到的帳戶與分類。再次開啟時先用，同時重新讀取。
  static ({
    String? key,
    List<Account> accounts,
    List<Category> categories,
    AddHabits habits,
  })?
  _memory;

  /// 手機裡存的使用習慣。通常比帳戶先到，慢了也不擋畫面。
  Future<void>? _saved;

  Future<void> _loadSaved() async {
    final owner = await _pin.ownerSoon();
    if (owner == null) return;
    final saved = await AddHabits.load('$owner.${_pin.ledgerId}');
    if (saved != null && form.habits.uses.isEmpty) form.setHabits(saved);
  }

  static void forget() => _memory = null;

  ApiClient get _api => ApiClient.instance;

  LedgerPin get _pin => form.pin;

  /// 還不知道使用者時是 null，不能拿到上一個人的清單。
  String? get _key =>
      _pin.knownUser.isEmpty ? null : '${_pin.knownUser}.${_pin.ledgerId}';

  /// 帳戶與分類。讀不到、手上也沒有時丟出錯誤。
  Future<void> loadData() => _pin.run(_loadData);

  Future<void> _loadData() async {
    final key = _key;
    final create = form.mode == AddMode.create;
    _saved ??= _loadSaved();
    final memory = _memory;
    final known = memory != null && key != null && memory.key == key;
    if (known && create && !form.ready) form.setHabits(memory.habits);
    // 帶入帳戶或分類名稱時等最新的清單，才不會對到已經改名的。
    if (known && create && !form.prefill.named && !form.ready) {
      form.setData(memory.accounts, memory.categories);
    }
    try {
      final [accounts, categories] = await Future.wait([
        _api.accounts(),
        _api.categories(),
      ]);
      final fresh = (
        key: key,
        accounts: _parse(accounts, Account.fromJson),
        categories: _parse(categories, Category.fromJson),
        habits: known ? memory.habits : form.habits,
      );
      _memory = fresh;
      form.setData(fresh.accounts, fresh.categories);
    } catch (_) {
      if (!known) rethrow;
      if (!form.ready) form.setData(memory.accounts, memory.categories);
    }
  }

  static List<T> _parse<T>(
    List<dynamic> rows,
    T Function(Map<String, dynamic>) read,
  ) => [
    for (final row in rows.whereType<Map>()) read(row.cast<String, dynamic>()),
  ];

  /// 讀一次近 90 天的交易，更新使用習慣與今天的支出。
  Future<void> loadHabits() => _pin.run(_loadHabits);

  Future<void> _loadHabits() async {
    await _saved;
    final before = form.habits;
    // 換到別本帳以後，手上的時差是那一本的。
    if (!_pin.current) return;
    final today = LedgerClock.today();
    final from = today.subtract(const Duration(days: AddHabits.days));
    try {
      final reply = await _api.transactions(
        dateFrom: LedgerDate.ymd(from),
        pageSize: 500,
      );
      final rows = _parse(reply.items, Txn.fromJson);
      final habits = AddHabits.from(rows, today: today, previous: before);
      // 金額已經帶好時，使用者第一個動作就是點分類，這時不能換位置。
      form.setHabits(
        habits,
        keepOrder: before.uses.isNotEmpty || form.mode != AddMode.create,
      );
      final memory = _memory;
      if (memory != null && memory.key == _key) {
        _memory = (
          key: memory.key,
          accounts: memory.accounts,
          categories: memory.categories,
          habits: habits,
        );
      }
      final day = LedgerDate.ymd(today);
      // 清單從最新的日期開始，讀到今天以前才算完整。
      if (!spent && (reply.pages <= 1 || rows.last.date.compareTo(day) < 0)) {
        todayExpense = rows
            .where(
              (t) =>
                  t.date == day && t.type == 'expense' && !t.excludeFromStats,
            )
            .fold<num>(0, (sum, t) => sum + t.amount);
      }
      shops = {
        for (final t in rows.reversed)
          if (t.note.trim().isNotEmpty && t.categoryId.isNotEmpty)
            t.note.trim(): t.categoryId,
      };
      final owner = await _pin.ownerSoon();
      if (owner != null) await habits.save('$owner.${_pin.ledgerId}');
    } catch (_) {
      // 沒有讀到就用預設的分類，提示也不寫今天共多少。
    }
  }

  /// 標籤讀不到時，選標籤的面板會再試一次。
  Future<bool> loadTags() => _pin.run(_loadTags);

  Future<bool> _loadTags() async {
    try {
      form.tags = _parse(await _api.tags(), TxnTag.fromJson);
      form.touch();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> loadRates() => _pin.run(_loadRates);

  Future<void> _loadRates() async {
    if (rates.isNotEmpty) return;
    try {
      final book = await _api.exchangeRateBook();
      rates = {
        for (final row in (book['rates'] as List).whereType<Map>())
          if (row['rateToTwd'] case final num rate) '${row['currency']}': rate,
      };
      form.touch();
    } catch (_) {
      // 沒有匯率時只是不寫約當台幣，存檔仍由伺服器換算。
    }
  }

  /// 編輯時，已經在伺服器上的照片。
  Future<void> loadUploaded() => _pin.run(_loadUploaded);

  Future<void> _loadUploaded() async {
    try {
      final rows = await _api.listTransactionAttachments(form.existing!.id);
      uploaded = [
        for (final row in rows.whereType<Map>()) row.cast<String, dynamic>(),
      ];
      form.touch();
    } catch (_) {
      // 照片讀不到不應擋住編輯。
    }
  }
}
