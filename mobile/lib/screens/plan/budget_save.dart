import '../../api_client.dart';
import '../../models.dart';
import 'budget_math.dart';
import 'plan_models.dart';
import 'plan_save.dart';

/// 一個分類要改成多少。[amount] 是 null 就是刪掉這筆預算。
class BudgetChange {
  const BudgetChange(this.categoryId, this.before, this.amount);

  /// 總預算是空字串。
  final String categoryId;

  /// 打開畫面時帳上是多少，沒有設過是 null。
  final num? before;
  final int? amount;
}

/// 存到一半停下來。[left] 是還沒存的。
class BudgetPartial implements Exception {
  const BudgetPartial(this.done, this.left, this.error);

  final int done;
  final List<BudgetChange> left;
  final Object error;
}

/// 別的裝置剛改過的分類，和現在帳上的金額。
class BudgetConflict implements Exception {
  const BudgetConflict(this.current);

  final Map<String, num?> current;
}

/// 把幾個分類的預算改成指定的金額。
///
/// 送出前先讀帳上現在的內容，已經一樣的就略過，所以沒收到回應時再按一次不會重複，
/// 也不會蓋掉別的裝置剛改的。使用者看過以後仍然要改，就把 [BudgetChange.before] 換成
/// 看到的金額再存一次。
Future<void> saveBudgets(String yearMonth, List<BudgetChange> changes) async {
  final api = ApiClient.instance;
  var now = await _read(yearMonth);
  final conflicts = <String, num?>{
    for (final change in changes)
      if (now[change.categoryId]?.amount case final amount
          when amount != change.before && amount != change.amount)
        change.categoryId: amount,
  };
  if (conflicts.isNotEmpty) throw BudgetConflict(conflicts);

  Map<String, dynamic> body(BudgetChange change) => {
    'categoryId': change.categoryId.isEmpty ? null : change.categoryId,
    'amount': change.amount,
    'yearMonth': yearMonth,
  };
  var done = 0;
  var tries = 0;
  for (var index = 0; index < changes.length;) {
    final change = changes[index];
    final current = now[change.categoryId];
    if (current?.amount == change.amount) {
      done++;
      index++;
      continue;
    }
    // 很舊的資料沒有修改時間，不送。
    final version = (current?.updatedAt ?? 0) > 0 ? current!.updatedAt : null;
    try {
      if (change.amount == null) {
        await api.deleteBudget(current!.id, expectedUpdatedAt: version);
      } else if (current == null) {
        await api.createBudget(body(change));
      } else {
        await api.updateBudget(current.id, {
          ...body(change),
          'expectedUpdatedAt': ?version,
        });
      }
    } catch (error) {
      // 4xx 是確定沒有存；404 與 409 是別處剛改過，和沒收到回應一樣重讀才知道。
      final refused =
          !planUncertain(error) &&
          !(error is ApiException &&
              const {404, 409}.contains(error.statusCode));
      if (refused) throw BudgetPartial(done, changes.sublist(index), error);
      try {
        now = await _read(yearMonth);
      } catch (_) {
        throw BudgetPartial(done, changes.sublist(index), const PlanUnsure());
      }
      final latest = now[change.categoryId]?.amount;
      if (latest != change.amount) {
        // 讀完到送出之間被改掉了：金額沒變就照新的版本再送，變了就請使用者選。
        if (!planUncertain(error)) {
          if (latest != current?.amount) {
            throw BudgetConflict({change.categoryId: latest});
          }
          if (++tries < 3) continue;
        }
        throw BudgetPartial(
          done,
          changes.sublist(index),
          planUncertain(error) ? const PlanUnsure() : error,
        );
      }
    }
    done++;
    index++;
  }
}

Future<Map<String, Budget>> _read(String yearMonth) async => {
  for (final row in planRows(await ApiClient.instance.budgets(yearMonth)))
    if (Budget.fromJson(row) case final budget)
      budget.isTotal ? '' : budget.categoryId!: budget,
};

/// 把上個月有、這個月還沒有的預算補過來。已經刪掉的分類略過。
List<BudgetChange> copyChanges({
  required Iterable<Budget> from,
  required Iterable<Budget> current,
  required Map<String, Category> categories,
}) {
  final own = {for (final b in current) b.categoryId ?? ''};
  return [
    for (final b in from)
      if (!own.contains(b.categoryId ?? '') &&
          (b.isTotal || categories.containsKey(b.categoryId)))
        BudgetChange(b.categoryId ?? '', null, b.amount.round()),
  ];
}
