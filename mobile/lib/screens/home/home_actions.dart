import '../transactions_screen.dart' show CashFlowType;
import 'home_data.dart';
import 'home_start.dart';

/// 首頁上按得到的東西要去哪裡，由 `DashboardScreen` 實作。
abstract interface class HomeActions {
  /// 不能切換帳本時是 null。
  void Function()? get openLedgers;

  /// 「帳本與成員」，還沒回覆的邀請在最上面。
  void openInvites();

  /// 這本帳有誰。
  void openMembers(String ledgerId);

  /// 換回個人帳本。
  void openPersonal();
  void openSearch();

  /// 沒給 [todo] 就是現在要處理的事。
  void openTodos([HomeTodo? todo]);

  /// [todo] 是這件事從哪一份來的，「沒有分類」要打開那個月的。
  void openTodo(HomeTodoKind kind, HomeTodo todo);
  void shiftMonth(int delta);
  void showCurrentMonth();
  void showMonth(DateTime month);
  void retry();

  /// 「12 月怎麼算的」。
  void openBreakdown();
  void openRouteTable();
  void showSpending();
  void openBudget();

  void addTransaction();
  void openTransaction(HomeTxn row);
  void openAllTransactions();

  /// 正在看的那個月的全部交易。
  void openMonthTransactions();
  void openCashFlow(CashFlowType type);
  void openDay(int day);
  void openCalendar();

  void openCategory(HomeCategory category, CashFlowType type);
  void openReports();
  void openRecurring();
  void openAccounts();
  void addAccount();

  /// 記錄信用卡還款。檢視者不能記，是 null。
  void Function()? get openRepay;

  /// 匯入以前的紀錄。
  void openImport();

  /// 使用教學的課程目錄。
  void openGuide();

  /// 收起引導卡。
  void putAwayStart(HomeStart start);
  void openStocks();
  void openGoals();
  void editHome();
}

/// 待處理的種類，照急的程度排。
enum HomeTodoKind { shortfall, invites, recurring, invoices, uncategorized }
