import '../../api_client.dart';
import '../accounts/accounts_store.dart' show parseAccounts;
import '../plan/budget_save.dart';
import '../plan/plan_save.dart';
import 'home_controller.dart' show HomeController;
import 'home_data.dart';
import 'home_start.dart';

/// 起步清單裡填的兩個數字。存好是 null，沒存好就是要寫在面板上的話。
///
/// 帳本在打開面板時就固定，之後換了帳本也不會存錯地方。
class StartSaver {
  final _ledger = PlanLedger();

  /// 這個月想花多少。別的裝置剛設好的月份維持原樣，其他的照樣存。
  Future<String?> budget(HomeData home, num amount) => _try(() async {
    for (final month in budgetMonths(home.month, home.daysLeft)) {
      try {
        await saveBudgets(HomeController.keyOf(month), [
          BudgetChange('', null, amount.round()),
        ]);
      } on BudgetConflict {
        continue;
      }
    }
  });

  /// 現在有多少錢。每次都用帳上最新的餘額換算；讀完到送出之間又記了一筆時，重讀一次再存。
  Future<String?> balance(num now) => _try(() async {
    final api = ApiClient.instance;
    for (var tries = 1; ; tries++) {
      final account = pocketOf(parseAccounts(await api.accounts()));
      if (account == null) return;
      try {
        return await api.updateAccount(account.id, {
          'initialBalance': openingBalance(account, now),
          if (account.updatedAt > 0) 'expectedUpdatedAt': account.updatedAt,
        });
      } on ApiException catch (error) {
        if (error.statusCode != 409 || tries >= 3) rethrow;
      }
    }
  });

  Future<String?> _try(Future<void> Function() save) async {
    try {
      await _ledger.run(save);
      return null;
    } on BudgetPartial catch (stopped) {
      return planSaveError(stopped.error);
    } catch (error) {
      return planSaveError(error);
    }
  }
}
