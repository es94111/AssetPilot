import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../api_client.dart';
import '../../home_preferences.dart';
import '../../l10n.dart';
import '../../ledger_changes.dart';
import '../../ledger_clock.dart';
import '../../offline/connectivity_service.dart';
import '../../offline/home_cache.dart';
import '../ledger_screen.dart' show LedgerOption;
import '../plan/plan_models.dart' show Goal, planRows;
import '../stocks/invest_models.dart' show Portfolio;
import 'home_data.dart';
import 'home_start.dart';

/// 自己另外讀資料的區塊。讀不到只影響這一塊，已經有的內容會留著。
class HomeSection<T> {
  HomeSection(this._fetch);

  final Future<T> Function() _fetch;
  T? data;
  bool loading = false;
  bool failed = false;
  int _request = 0;

  Future<void> load(VoidCallback changed) async {
    final request = ++_request;
    loading = true;
    changed();
    try {
      final next = await _fetch();
      if (request != _request) return;
      data = next;
      failed = false;
    } catch (_) {
      if (request != _request) return;
      failed = true;
    }
    loading = false;
    changed();
  }
}

/// 首頁的資料：哪個月、讀到什麼、有沒有更新成功，還有版面設定。
class HomeController extends ChangeNotifier {
  HomeController({required this._userId, this.onCurrentLoaded});

  /// 讀到本月的新資料時呼叫，用來更新桌面小工具。
  final void Function(HomeData data)? onCurrentLoaded;

  static const _store = HomePreferenceStore();
  final _api = ApiClient.instance;
  final _months = <String, ({HomeData data, DateTime savedAt})>{};
  String _userId;
  int _request = 0;
  bool _disposed = false;
  Timer? _slowTimer;

  /// 正在看的月份。null 是本月，由伺服器依帳本時區決定。
  DateTime? _month;
  String? _currentKey;

  HomeData? data;
  DateTime? savedAt;
  bool loading = false;

  /// 最近一次更新失敗。[data] 可能還留著上次的內容。
  bool failed = false;

  /// 沒讀到是因為伺服器還是舊的版本，沒有首頁的資料。再試一次也一樣，要等它更新。
  bool serverOld = false;

  /// 上次開 App 留下的內容，還在等新的。
  bool waitingFresh = false;

  /// 目前帳本的名稱。共享帳本在名稱讀到以前是空的。
  late String ledgerName = _api.isPersonalLedger ? trKey('ledgerPersonal') : '';
  Future<void> _namingLedger = Future.value();

  HomeLayoutPreference layout = HomeLayoutPreference.defaults();
  bool _layoutPending = false;
  Future<void> _saving = Future.value();
  Future<void> _layoutRead = Future.value();

  /// 版面在這裡改過、存好過幾次。在那以前就送出的讀取，帶回來的是舊的版面。
  int _layoutEdits = 0;

  late final worth = HomeSection<List<HomeWorthPoint>>(
    () async => HomeWorthPoint.list(await _api.netWorth()),
  );
  late final invest = HomeSection<Portfolio>(() async {
    final json = await _api.stocks();
    // 回應不是持股資料時當成讀不到，不能說成沒有持股。
    if (json['stocks'] is! List || json['portfolioSummary'] is! Map) {
      throw const FormatException('stocks');
    }
    return Portfolio.fromJson(json);
  });
  late final goals = HomeSection<List<Goal>>(
    () async => [
      for (final row in planRows(await _api.goals())) Goal.fromJson(row),
    ],
  );

  /// 帳目可能變了，上面三塊要重讀。中途換了月份也不能忘記。
  bool _sectionsStale = false;

  /// 畫面上的月份。還沒讀到資料時先用帳本時區的今天。
  DateTime get month {
    final now = LedgerClock.now();
    return _month ?? data?.month ?? DateTime(now.year, now.month);
  }

  bool get isCurrent => _month == null;

  /// 最後收到的一份，不管是哪個月。總資產和接下來 7 天都是「現在」的事，換月份
  /// 還在讀的時候繼續用它，不必整頁變成空框。
  HomeData? latest;
  int _sent = 0, _latestSent = 0;

  void _adoptLatest(HomeData next, int sent) {
    if (sent < _latestSent) return;
    _latestSent = sent;
    latest = next;
    // 每個月的回應都有帳本的今天。還沒讀到本月就先看別的月份時，才知道哪個月是本月。
    _currentKey = keyOf(next.today);
  }

  /// 要處理的事。這是「現在」的事，看過去的月份時不變。
  HomeTodo? get todo => _current?.todo ?? data?.todo;
  HomeData? _current;
  int _currentRequest = 0;

  int get todoCount {
    final todo = this.todo;
    if (todo == null) return 0;
    final shortfall = todo.shortfall == null ? 0 : 1;
    // 檢視者改不了其他的，不叫他去處理。
    if (_api.activeLedgerReadOnly) return shortfall;
    return todo.invoices + todo.uncategorized + todo.recurring + shortfall;
  }

  static String keyOf(DateTime month) =>
      '${month.year}-${month.month.toString().padLeft(2, '0')}';

  Future<void> start() async {
    _layoutRead = _loadSavedLayout();
    _namingLedger = _loadLedgerName();
    ConnectivityService.instance.isOnline.addListener(_onConnectivity);
    ledgerRevision.addListener(_onLedgerChanged);
    LedgerClock.day.addListener(_onNewDay);
    unawaited(_loadSaved());
    await load();
  }

  @override
  void dispose() {
    _disposed = true;
    _slowTimer?.cancel();
    ConnectivityService.instance.isOnline.removeListener(_onConnectivity);
    ledgerRevision.removeListener(_onLedgerChanged);
    LedgerClock.day.removeListener(_onNewDay);
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _onConnectivity() {
    if (ConnectivityService.instance.online && failed) unawaited(load());
  }

  /// 重讀整頁。正在看過去的月份時，待處理與小工具也要新的。
  Future<void> refresh() =>
      Future.wait([load(), if (!isCurrent) _loadCurrentQuietly()]);

  void _onLedgerChanged() {
    // 版面可能是換帳本以前打開的編輯畫面存的。
    _layoutRead = _loadSavedLayout();
    unawaited(refresh());
  }

  /// 帳本的「今天」換了一天。沒有自己選月份的人，跟著到新的月份；自己選了的留在
  /// 原處，只更新「幾天後」這些和今天有關的。
  void _onNewDay() {
    final today = LedgerClock.day.value;
    _currentKey = keyOf(today);
    if (!loading && latest != null && latest!.today != today) {
      unawaited(refresh());
    }
  }

  /// 不換畫面，只更新待處理與桌面小工具。
  Future<void> _loadCurrentQuietly() async {
    final request = ++_currentRequest;
    final sent = ++_sent;
    final ledger = _api.activeLedgerId;
    try {
      final next = HomeData.fromJson(await _api.home());
      if (_disposed || _api.activeLedgerId != ledger) return;
      _adoptLatest(next, sent);
      if (request == _currentRequest) _adoptCurrent(next, DateTime.now());
      _changed();
    } catch (_) {
      // 下次讀到本月時再更新。
    }
  }

  void _adoptCurrent(HomeData next, DateTime savedAt) {
    _current = next;
    _currentKey = keyOf(next.month);
    _months[_currentKey!] = (data: next, savedAt: savedAt);
    onCurrentLoaded?.call(next);
  }

  /// 還沒連上時，先顯示上次留在這台裝置的內容。
  Future<void> _loadSaved() async {
    final ledger = _api.activeLedgerId;
    final saved = await HomeCache.read(ledger);
    if (_disposed || saved == null || data != null || _month != null) return;
    if (_api.activeLedgerId != ledger) return;
    try {
      data = HomeData.fromJson(saved.body);
    } catch (_) {
      return; // 舊版存的格式，等新的
    }
    latest ??= data;
    savedAt = saved.savedAt;
    _currentKey = keyOf(data!.month);
    _months[_currentKey!] = (data: data!, savedAt: saved.savedAt);
    _current ??= data;
    if (saved.ledger.isNotEmpty) ledgerName = saved.ledger;
    // 一兩秒內就會更新時不多說，免得一閃而過。
    if (loading) {
      _slowTimer = Timer(const Duration(milliseconds: 1500), () {
        if (!loading) return;
        waitingFresh = true;
        _changed();
      });
    }
    _changed();
  }

  /// 讀目前這個月。失敗時留著上次的內容。[sections] 是總資產走勢、投資與目標也要
  /// 重讀，只是換月份時不用。
  Future<void> load({bool sections = true}) async {
    final request = ++_request;
    final sent = ++_sent;
    _sectionsStale |= sections;
    final month = _month;
    final currentRequest = month == null ? ++_currentRequest : 0;
    final ledger = _api.activeLedgerId;
    final edits = _layoutEdits;
    loading = true;
    _changed();
    try {
      final json = await _api.home(month == null ? null : keyOf(month));
      // 先知道有沒有還沒送出的版面，才不會被伺服器的舊版面蓋掉。
      await _layoutRead;
      if (_disposed || _api.activeLedgerId != ledger) return;
      final next = HomeData.fromJson(json);
      final now = DateTime.now();
      _adoptLatest(next, sent);
      // 比較慢的舊回應，不能蓋掉後來讀到的待處理與內容。
      final newest = month == null && currentRequest == _currentRequest;
      if (newest) _adoptCurrent(next, now);
      if (request == _request) {
        data = next;
        savedAt = now;
        failed = serverOld = false;
        // 手機的日期和帳本不同時，選到的可能就是本月。
        if (month != null && keyOf(month) == _currentKey) _month = null;
        _months[keyOf(next.month)] = (data: next, savedAt: now);
      }
      // 內容換好了才更新「今天」，不然會以為這份是昨天的又讀一次。
      if (newest) unawaited(LedgerClock.learn(json, ledgerId: ledger));
      if (request != _request) return;
      _adoptLayout(edits == _layoutEdits ? next.layout : null);
      if (next.current) unawaited(_remember(json, ledger, now));
      _loadSections(refresh: _sectionsStale);
      _sectionsStale = false;
    } catch (error) {
      if (_disposed || request != _request) return;
      failed = true;
      serverOld = error is ApiException && error.serverOld;
      if (error is ApiException &&
          !serverOld &&
          const [403, 404].contains(error.statusCode) &&
          _api.activeLedgerId == ledger) {
        _forget();
      }
    }
    loading = false;
    waitingFresh = false;
    _slowTimer?.cancel();
    _changed();
  }

  /// 沒有權限或帳本已經不在，之前的內容也不能再看，和網頁相同。
  void _forget() {
    data = latest = _current = null;
    savedAt = null;
    _months.clear();
    for (final section in [worth, invest, goals]) {
      section.data = null;
    }
    unawaited(HomeCache.clear());
  }

  /// 往前或往後一個月。未來的月份沒有東西可看，所以停在本月。
  void shiftMonth(int delta) {
    final target = DateTime(month.year, month.month + delta);
    final current = _currentKey ?? keyOf(LedgerClock.now());
    if (keyOf(target).compareTo(current) > 0) return;
    showMonth(keyOf(target) == current ? null : target);
  }

  /// null 是回到本月，由伺服器決定是哪個月。
  void showMonth(DateTime? target) {
    _month = target;
    final saved = _months[target == null ? _currentKey : keyOf(target)];
    data = saved?.data;
    savedAt = saved?.savedAt;
    failed = serverOld = waitingFresh = false;
    unawaited(load(sections: false));
  }

  Future<void> _loadLedgerName() async {
    if (_api.isPersonalLedger) return;
    final id = _api.activeLedgerId;
    try {
      for (final row in (await _api.ledgers()).whereType<Map>()) {
        final ledger = LedgerOption.fromJson(row.cast<String, dynamic>());
        if (ledger.id == id) ledgerName = ledger.displayName;
      }
      _changed();
    } catch (_) {
      // 名稱讀不到就沿用上次的。
    }
  }

  Future<void> _remember(
    Map<String, dynamic> body,
    String ledger,
    DateTime savedAt,
  ) async {
    await _namingLedger;
    // 等的時候可能已經登出或換了帳本，不能把舊的寫回去。
    if (!_api.isLoggedIn || _api.activeLedgerId != ledger) return;
    await HomeCache.write(
      ledgerId: ledger,
      ledger: ledgerName,
      savedAt: savedAt,
      body: body,
    );
  }

  // ── 引導卡 ────────────────────────────────────────────────

  /// 在這裡收起來的。伺服器也會記住，下一次讀首頁就不再給。
  final _putAway = <String>{};

  /// 現在要放的引導卡。
  HomeStart? get startCard => switch (data?.start) {
    final start? when !_putAway.contains(start.name) => start,
    _ => null,
  };

  /// 收起來，或放回去。馬上換，存不進去就恢復原樣並回傳 false。
  Future<bool> putAwayStart(HomeStart start, {bool away = true}) async {
    void set(bool away) {
      away ? _putAway.add(start.name) : _putAway.remove(start.name);
      _changed();
    }

    set(away);
    final ledger = _api.activeLedgerId;
    try {
      await _api.putAwayStart(start.name, away: away);
      // 留在手機裡的那一份也改，下次打開 App、還沒連上時才不會又出現。
      if (away) {
        await HomeCache.putAwayStart(ledger, start.name);
      } else {
        // 收起來以後讀過的首頁已經沒有卡片，要再讀一次才放得回來。
        unawaited(load(sections: false));
      }
      return true;
    } catch (_) {
      set(!away);
      return false;
    }
  }

  // ── 另外讀的區塊 ──────────────────────────────────────────

  void _loadSections({bool refresh = false}) {
    if (latest == null) return;
    for (final (id, section) in [
      ('netWorth', worth),
      ('invest', invest),
      ('goals', goals),
    ]) {
      if (!layout.isVisible(id)) continue;
      if (refresh || (section.data == null && !section.loading)) {
        unawaited(section.load(_changed));
      }
    }
  }

  void retry(HomeSection<Object?> section) => unawaited(section.load(_changed));

  // ── 版面 ──────────────────────────────────────────────────

  set userId(String value) {
    if (value == _userId) return;
    _userId = value;
    _layoutRead = _loadSavedLayout();
  }

  Future<void> _loadSavedLayout() async {
    final userId = _userId;
    final saved = await _store.loadHomeLayout(userId: userId);
    if (_disposed || saved == null || userId != _userId || _layoutPending) {
      return;
    }
    if (saved.pending) {
      // 上次離線時改的，還沒存到伺服器。
      layout = saved.layout;
      _layoutPending = true;
      if (data != null) unawaited(_pushLayout());
    } else if (data?.layout == null) {
      layout = saved.layout;
    }
    _changed();
  }

  void _adoptLayout(HomeLayoutPreference? next) {
    if (_layoutPending) {
      unawaited(_pushLayout());
      return;
    }
    if (next == null) return;
    layout = next;
    unawaited(_store.saveHomeLayout(next, pending: false, userId: _userId));
  }

  /// 馬上套用，再存到伺服器。回傳 false 是只存在這台裝置，下次連上會再送。
  Future<bool> saveLayout(HomeLayoutPreference next) async {
    layout = next;
    _layoutPending = true;
    _layoutEdits++;
    _changed();
    _loadSections();
    await _store.saveHomeLayout(next, pending: true, userId: _userId);
    await _pushLayout();
    return !_layoutPending;
  }

  // 一次只送一個，後面改的才不會被前面的蓋掉。
  Future<void> _pushLayout() => _saving = _saving.then((_) async {
    if (!_layoutPending || _disposed) return;
    final sent = layout;
    try {
      await _api.saveHomeLayout(sent.toJson());
      _layoutEdits++;
      if (sent != layout) return;
      _layoutPending = false;
      await _store.saveHomeLayout(sent, pending: false, userId: _userId);
    } catch (_) {
      // 留著 pending，下次讀到首頁時再送。
    }
  });
}
