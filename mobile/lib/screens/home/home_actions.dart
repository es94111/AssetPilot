import '../transactions_screen.dart' show CashFlowType;
import 'home_data.dart';

/// 首頁上按得到的東西要去哪裡，由 `DashboardScreen` 實作。
abstract interface class HomeActions {
  /// 不能切換帳本時是 null。
  void Function()? get openLedgers;
  void openSearch();
  void openTodos();
  void openTodo(HomeTodoKind kind);
  void shiftMonth(int delta);
  void retry();

  /// 「12 月怎麼算的」。
  void openBreakdown();
  void openRouteTable();
  void showSpending();
  void openBudget();

  void addTransaction();
  void openTransaction(HomeTxn row);
  void openAllTransactions();
  void openCashFlow(CashFlowType type);
  void openDay(int day);
  void openCalendar();

  /// [category] 是 null 時打開報表（「其他 N 類」）。
  void openCategory(HomeCategory? category);
  void openReports();
  void openRecurring();
  void openAccounts();

  /// 記錄信用卡還款。檢視者不能記，是 null。
  void Function()? get openRepay;

  /// 匯入以前的紀錄，App 沒有這一頁，會打開網頁版。
  void openImport();
  void openStocks();
  void openGoals();
  void editHome();
}

/// 待處理的種類，照急的程度排。
enum HomeTodoKind { shortfall, recurring, invoices, uncategorized }
