import 'dart:async';

import '../../api_client.dart';
import '../../app_widget_sync.dart';
import '../../models.dart';
import '../../platform/widget_snapshot_service.dart';
import 'home_controller.dart';
import 'home_data.dart';

/// 首頁讀到本月資料後，更新 Android 與 iPhone 的桌面小工具。
///
/// 小工具只反映個人帳本（issue #281）：切到共享帳本時不覆寫，否則會把共享帳本的
/// 數字與個人快取混在一起。
void syncHomeWidgets(HomeData data) {
  final api = ApiClient.instance;
  if (!api.isLoggedIn || !api.isPersonalLedger) return;
  final login = api.loginCount;
  final ledger = api.activeLedgerId;
  bool current() =>
      api.loginCount == login &&
      api.isLoggedIn &&
      api.activeLedgerId == ledger &&
      api.isPersonalLedger;
  final dashboard = data.toDashboard();
  unawaited(AppWidgetSync.updateDashboard(dashboard));
  unawaited(
    WidgetSnapshotService.updateFromDashboard(
      dashboard,
      isPersonalLedger: true,
      isCurrent: current,
    ),
  );
  unawaited(_syncOthers(HomeController.keyOf(data.month), current));
}

/// 投資、預算與提醒的小工具要另外的資料。
Future<void> _syncOthers(String yearMonth, bool Function() current) async {
  try {
    final api = ApiClient.instance;
    List<T> rows<T>(List<dynamic> raw, T Function(Map<String, dynamic>) read) =>
        [for (final e in raw) read((e as Map).cast<String, dynamic>())];

    final stocks = await api.stocks();
    if (!current()) return;
    await AppWidgetSync.updatePortfolio(
      PortfolioSummary.fromJson(
        (stocks['portfolioSummary'] as Map? ?? {}).cast<String, dynamic>(),
      ),
    );
    if (!current()) return;
    final budgets = rows(await api.budgets(yearMonth), Budget.fromJson);
    if (!current()) return;
    final categories = rows(await api.categories(), Category.fromJson);
    if (!current()) return;
    final recurring = rows(await api.recurring(), Recurring.fromJson);
    if (!current()) return;
    final accounts = rows(await api.accounts(), Account.fromJson);
    // 讀到一半換成共享帳本，後面讀到的就不是個人的了。
    if (!current()) return;
    final categoryNames = {for (final c in categories) c.id: c.name};
    await AppWidgetSync.updateBudgetAlerts(
      yearMonth: yearMonth,
      budgets: budgets,
      categoryNames: categoryNames,
    );
    if (!current()) return;
    await AppWidgetSync.updateRecurringReminders(
      recurring: recurring,
      categoryNames: categoryNames,
      accountNames: {for (final a in accounts) a.id: a.name},
      accounts: accounts,
    );
  } catch (_) {
    // 小工具更新失敗不影響首頁。
  }
}
