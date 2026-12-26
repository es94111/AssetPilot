import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../home_preferences.dart';
import '../l10n.dart';
import '../ledger_changes.dart';
import '../ledger_pages.dart';
import '../offline/connectivity_service.dart';
import '../ui/charts/charts.dart';
import '../ui/ui.dart';
import 'accounts/accounts_store.dart' show parseAccounts;
import 'accounts/repay_screen.dart';
import 'accounts_screen.dart';
import 'budgets_screen.dart';
import 'calendar/calendar_screen.dart';
import 'home/home_actions.dart';
import 'home/home_body.dart';
import 'home/home_controller.dart';
import 'home/home_data.dart';
import 'home/home_editor.dart';
import 'home/home_hero.dart';
import 'home/home_sheets.dart';
import 'home/home_transactions.dart';
import 'home/home_widgets_sync.dart';
import 'ledger_title.dart';
import 'plan/plan_screen.dart';
import 'recurring_screen.dart';
import 'reports_screen.dart';
import 'stocks_screen.dart';
import 'transaction_detail_screen.dart';
import 'transaction_form_screen.dart';
import 'transactions/tx_drafts.dart';
import 'transactions/tx_tag_sheet.dart' show txOpenWeb;
import 'transactions_screen.dart';

/// 首頁。資料在 `HomeController`，畫面在 `home/`，這裡只負責組合與換頁。
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    this.onLedgerChanged,
    this.preferenceUserId = '',
  });

  /// 換帳本後讓整個 App 重新讀資料。沒給時頂欄只顯示帳本名稱，不能切換。
  final VoidCallback? onLedgerChanged;
  final String preferenceUserId;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver
    implements HomeActions {
  late final _home = HomeController(
    userId: widget.preferenceUserId,
    onCurrentLoaded: syncHomeWidgets,
  );
  final _spendingKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_home.start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _home.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant DashboardScreen old) {
    super.didUpdateWidget(old);
    _home.userId = widget.preferenceUserId;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 隔了一陣子回來，「今天」和天空可能都不一樣了。
    final saved = _home.savedAt;
    if (state == AppLifecycleState.resumed &&
        saved != null &&
        !_home.loading &&
        DateTime.now().difference(saved) > const Duration(minutes: 10)) {
      unawaited(_home.load());
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _home,
      amountsHidden,
      ApiClient.instance.activeLedgerReadOnlyChanges,
      ConnectivityService.instance.isOnline,
    ]),
    builder: (context, _) => HomeUnderlay(child: Builder(builder: _page)),
  );

  Widget _page(BuildContext context) {
    final media = MediaQuery.of(context);
    final width = media.size.width;
    final side = width >= ApLayout.tablet ? 24.0 : 16.0;
    final barHeight = apIsApple(context) ? 48.0 : 56.0;
    final readOnly = ApiClient.instance.activeLedgerReadOnly;
    final data = _home.data;
    final now = TimeOfDay.now();
    return LayoutBuilder(
      builder: (context, box) {
        final margin = math.max(
          side + math.max(media.padding.left, media.padding.right),
          (box.maxWidth - ApLayout.content) / 2,
        );
        return RefreshIndicator.adaptive(
          onRefresh: _home.load,
          edgeOffset: media.padding.top + barHeight,
          color: context.ap.accentText,
          backgroundColor: context.ap.raised,
          child: ApSkyPage(
            controller: PrimaryScrollController.maybeOf(context),
            physics: const AlwaysScrollableScrollPhysics(),
            hour: data?.hour ?? now.hour + now.minute / 60,
            barHeight: barHeight,
            // 頂欄的按鈕自己有 8 的留白，內容再往內 8 對齊。
            horizontal: margin - 8,
            barBuilder: (context, color) => HomeBar(
              color: color,
              readOnly: readOnly,
              todoCount: _home.todoCount,
              actions: this,
            ),
            hero: HomeHero(
              home: _home,
              hidden: amountsHidden.value,
              readOnly: readOnly,
              offline: !ConnectivityService.instance.online,
              actions: this,
            ),
            slivers: [
              // 還沒送出的帳不在下面的數字裡，所以放在最前面說。
              SliverToBoxAdapter(
                child: TxDraftWatcher(
                  builder: (_, count) => count.offline == 0
                      ? const SizedBox.shrink()
                      : TxDraftNotice(
                          onTap: _openDrafts,
                          padding: EdgeInsets.fromLTRB(margin, 0, margin, 10),
                        ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  margin,
                  0,
                  margin,
                  ApScaffold.bottomPadding(context),
                ),
                sliver: SliverToBoxAdapter(
                  child: HomeBody(
                    home: _home,
                    hidden: amountsHidden.value,
                    readOnly: readOnly,
                    offline: !ConnectivityService.instance.online,
                    spendingKey: _spendingKey,
                    actions: this,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ── 換頁 ──────────────────────────────────────────────────

  void _push(Widget page) => unawaited(
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page)),
  );

  // 換帳本會重建首頁，已經打開的清單還在，所以現在就把要通知的對象交給它。
  void _pushTransactions({
    ({DateTime month, CashFlowType type})? cashFlow,
    DateTime? day,
    String? categoryId,
  }) => _push(
    HomeTransactions(
      cashFlow: cashFlow,
      day: day,
      categoryId: categoryId,
      onLedgerChanged: widget.onLedgerChanged,
    ),
  );

  Future<void> _openDrafts() async {
    final opened = await txOpenDrafts(
      context,
      onLedgerChanged: widget.onLedgerChanged,
      onPosted: _home.load,
    );
    if (opened && mounted) unawaited(_home.load());
  }

  Future<void> _openWeb(String path) => txOpenWeb(context, path);

  @override
  VoidCallback? get openLedgers => widget.onLedgerChanged == null
      ? null
      : () => unawaited(
          openLedgerSwitcher(context, onChanged: widget.onLedgerChanged),
        );

  // App 的搜尋就在交易頁最上面。
  @override
  void openSearch() => openAllTransactions();

  @override
  void openTodos() => unawaited(showHomeTodos(context, _home.todo, this));

  @override
  void openTodo(HomeTodoKind kind) {
    switch (kind) {
      case HomeTodoKind.shortfall:
        openAccounts();
      case HomeTodoKind.recurring:
        openRecurring();
      case HomeTodoKind.invoices:
        unawaited(_openWeb('/finance/invoices'));
      case HomeTodoKind.uncategorized:
        _openCategoryId('__uncategorized__');
    }
  }

  @override
  void shiftMonth(int delta) => _home.shiftMonth(delta);

  @override
  void retry() => unawaited(_home.load());

  @override
  void openBreakdown() {
    if (_home.data case final data?) {
      unawaited(showHomeBreakdown(context, data, this));
    }
  }

  @override
  void openRouteTable() {
    if (_home.data case final data?) {
      unawaited(showHomeRouteTable(context, data));
    }
  }

  @override
  void showSpending() {
    final target = _spendingKey.currentContext;
    if (target == null) return openReports(); // 這一塊被關掉了
    unawaited(
      Scrollable.ensureVisible(
        target,
        alignment: .15,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : ApTime.chart,
        curve: ApTime.ease,
      ),
    );
  }

  @override
  void openBudget() => _push(const BudgetsScreen());

  @override
  void addTransaction() {
    if (ApiClient.instance.activeLedgerReadOnly) return;
    unawaited(
      Navigator.of(context, rootNavigator: true).push<bool>(
        MaterialPageRoute(builder: (_) => const TransactionFormScreen()),
      ),
    );
  }

  bool _openingTransaction = false;

  @override
  Future<void> openTransaction(HomeTxn row) async {
    // 網路慢時會多按幾下，只打開第一下的那一筆。
    if (_openingTransaction) return;
    final txn = row.txn;
    // 轉帳要知道對方帳戶的名稱，首頁的資料裡沒有。
    var to = '';
    if (txn.toAccountId.isNotEmpty) {
      _openingTransaction = true;
      try {
        for (final raw in await ApiClient.instance.accounts()) {
          if (raw is Map && '${raw['id']}' == txn.toAccountId) {
            to = '${raw['name'] ?? ''}';
          }
        }
      } catch (_) {
        // 沒有名稱也能看明細。
      } finally {
        _openingTransaction = false;
      }
      if (!mounted) return;
    }
    _push(
      TransactionDetailScreen(
        transaction: txn,
        categoryName: txn.catName ?? trKey('dashboardUncategorized'),
        accountName: row.account,
        transferAccountName: to,
      ),
    );
  }

  @override
  void openAllTransactions() => _pushTransactions();

  @override
  void openCashFlow(CashFlowType type) =>
      _pushTransactions(cashFlow: (month: _home.month, type: type));

  @override
  void openDay(int day) => _pushTransactions(
    day: DateTime(_home.month.year, _home.month.month, day),
  );

  @override
  void openCategory(HomeCategory? category) => category == null
      ? openReports()
      : _openCategoryId(
          category.id.isEmpty ? '__uncategorized__' : category.id,
        );

  void _openCategoryId(String id) => _pushTransactions(
    cashFlow: (month: _home.month, type: CashFlowType.expense),
    categoryId: id,
  );

  @override
  void openReports() {
    final month = _home.month;
    _push(
      ReportsScreen(
        initialRange: DateTimeRange(
          start: month,
          end: DateTime(month.year, month.month + 1, 0),
        ),
      ),
    );
  }

  @override
  void openCalendar() => _push(const CalendarScreen());

  @override
  void openRecurring() => _push(const RecurringScreen());

  @override
  void openAccounts() => _push(const AccountsScreen());

  /// 按「信用卡欠款」直接記還款。帳戶讀不到時改開帳戶頁，那裡會說明原因。
  @override
  VoidCallback? get openRepay =>
      ApiClient.instance.activeLedgerReadOnly ? null : _repay;

  bool _openingRepay = false;

  Future<void> _repay() async {
    if (_openingRepay) return;
    _openingRepay = true;
    try {
      final accounts = parseAccounts(await ApiClient.instance.accounts());
      if (!mounted) return;
      unawaited(
        Navigator.of(context, rootNavigator: true).push<bool>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => RepayScreen(accounts: accounts),
          ),
        ),
      );
    } catch (_) {
      if (mounted) openAccounts();
    } finally {
      _openingRepay = false;
    }
  }

  @override
  void openImport() => unawaited(_openWeb('/settings/export'));

  @override
  void openStocks() => _push(const StocksScreen());

  @override
  void openGoals() => _push(const PlanScreen(tab: PlanTab.goals));

  @override
  Future<void> editHome() async {
    final before = _home.layout;
    final userId = widget.preferenceUserId;
    final next = await Navigator.of(context, rootNavigator: true)
        .push<HomeLayoutPreference>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => KeepOpen(child: HomeEditor(initial: before)),
          ),
        );
    if (next == null) return;
    if (!mounted) {
      // 編輯時點通知換了帳本，首頁已經換成新的。先存在手機裡，再請它來讀。
      await const HomePreferenceStore().saveHomeLayout(
        next,
        pending: true,
        userId: userId,
      );
      ledgerChanges.value++;
      return;
    }
    final synced = await _home.saveLayout(next);
    if (!mounted) return;
    apToast(
      context,
      trKey(synced ? 'uiAppHomeEditSaved' : 'uiAppHomeEditSavedHere'),
      onAction: () async {
        await _home.saveLayout(before);
        if (mounted) apToast(context, trKey('uiAppHomeEditRestored'));
      },
    );
  }
}
