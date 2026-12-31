import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../accounts/accounts_store.dart' show parseAccounts;
import '../add/plain_error.dart' show AddRefusal;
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

  /// 這個月想花多少。別的裝置剛設好的月份維持原樣；是這個月的話，[onTaken] 說已經設成多少。
  Future<String?> budget(
    HomeData home,
    num amount, {
    void Function(num amount)? onTaken,
  }) => _try(() async {
    final months = budgetMonths(home.month, home.daysLeft);
    // 這個月最後才存：它一存好這一件就算做完，下個月沒存到也看不出來了。
    for (final month in months.reversed) {
      try {
        await saveBudgets(HomeController.keyOf(month), [
          BudgetChange('', null, amount.round()),
        ]);
      } on BudgetConflict catch (other) {
        if (month == months.first) onTaken?.call(other.current[''] ?? 0);
      }
    }
  });

  /// 「現在有多少錢」會填進哪個帳戶，沒有可以填的是 null。
  Future<Account?> pocket() => _ledger.run(_findPocket);

  Future<Account?> _findPocket() async =>
      pocketOf(parseAccounts(await _ledger.api.accounts()));

  /// 現在有多少錢，可以是 0。每次都用帳上最新的餘額換算；讀完到送出之間帳戶被別處改過時，
  /// 重讀一次再存。
  Future<String?> balance(num now) => _try(() async {
    final api = _ledger.api;
    for (var tries = 1; ; tries++) {
      final account = await _findPocket();
      if (account == null) throw AddRefusal(trKey('uiStartNoAccount'));
      final opening = openingBalance(account, now);
      try {
        await api.updateAccount(account.id, {
          'initialBalance': opening,
          if (account.updatedAt > 0) 'expectedUpdatedAt': account.updatedAt,
        });
        // 剛好是 0 時，帳上和沒填過一樣，另外記下填過了。
        if (opening == 0) await api.putAwayStart(balanceFilled, away: true);
        return;
      } on ApiException catch (error) {
        if (error.statusCode == 409 && tries < 3) continue;
        // 已經送出了，沒收到回應就不知道有沒有存好。
        throw planUncertain(error) ? const PlanUnsure() : error;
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
