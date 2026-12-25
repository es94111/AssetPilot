import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../plan/plan_save.dart';

/// 固定在打開時那本帳的分類讀寫。
class CategorySaver {
  CategorySaver() : ledger = PlanLedger();

  final PlanLedger ledger;
  ApiClient get _api => ledger.api;

  late final _create = PlanCreate<Category>(
    list: list,
    idOf: (category) => category.id,
    same: _same,
  );

  Future<List<Category>> list() async => [
    for (final row in await ledger.run(_api.categories))
      Category.fromJson((row as Map).cast<String, dynamic>()),
  ];

  static bool _same(Category category, Map<String, dynamic> body) =>
      category.name == body['name'] &&
      category.type == body['type'] &&
      category.parentId == body['parentId'];

  /// 新增。沒收到回應時先看帳上有沒有，不會多一個。
  Future<PlanSaved> create(Map<String, dynamic> body) => _create.run(
    body,
    post: () => ledger.run(() => _api.createCategory(body)),
    put: (id) => ledger.run(() => _api.updateCategory(id, body)),
  );

  Future<PlanSaved> update(String id, Map<String, dynamic> body) async {
    try {
      await ledger.run(() => _api.updateCategory(id, body));
      return PlanSaved.saved;
    } on ApiException catch (error) {
      if (error.statusCode == 404) return PlanSaved.gone;
      if (!planUncertain(error)) rethrow;
    } catch (_) {
      // 沒收到可以用的回應，下面再確認。
    }
    try {
      final now = (await list()).where((c) => c.id == id).firstOrNull;
      if (now != null &&
          _same(now, body) &&
          now.color.toLowerCase() == '${body['color']}'.toLowerCase()) {
        return PlanSaved.saved;
      }
    } catch (_) {
      // 還是連不上。
    }
    throw const PlanUnsure();
  }

  /// 有幾筆交易用到，包含子分類。
  Future<int> total(String id) async =>
      (await ledger.run(() => _api.transactions(categoryId: id, pageSize: 1)))
          .total;
}

/// 還用到這個分類的東西。[total] 包含子分類的交易。
class CategoryUses {
  const CategoryUses(this.total, this.rules, this.plans);

  final int total;

  /// 固定收支與預算、存錢目標的名稱。
  final List<String> rules, plans;
}

/// 有些交易不能從這裡改（例如落單的國外刷卡手續費），分類就還不能刪。
class CategoryLeftOver implements Exception {
  const CategoryLeftOver(this.count);

  final int count;
}

/// 刪除分類。有交易時先改到別的分類，伺服器不接受直接刪。
class CategoryRemover {
  CategoryRemover(this.category, this.children) : _saver = CategorySaver();

  final Category category;
  final List<Category> children;
  final CategorySaver _saver;

  ApiClient get _api => ApiClient.instance;
  T _run<T>(T Function() action) => _saver.ledger.run(action);

  /// 刪除前先看清楚。交易筆數一定要讀到，其他的讀不到就不寫。
  Future<CategoryUses> uses(String yearMonth) async {
    final ids = {category.id, for (final child in children) child.id};
    Future<List<Map<String, dynamic>>> mine(
      Future<List<dynamic>> Function() read,
    ) async {
      try {
        return [
          for (final row in await _run(read))
            if (row is Map && ids.contains(row['categoryId'])) row.cast(),
        ];
      } catch (_) {
        return const [];
      }
    }

    final (total, rules, budgets, goals) = await (
      _saver.total(category.id),
      mine(_api.recurring),
      mine(() => _api.budgets(yearMonth)),
      mine(_api.goals),
    ).wait;
    return CategoryUses(
      total,
      [
        for (final rule in rules)
          if (rule['isActive'] != false)
            '${rule['note'] ?? ''}'.trim().isEmpty
                ? category.name
                : '${rule['note']}'.trim(),
      ],
      [
        if (budgets.isNotEmpty) trKey('uiCategoriesDelBudget'),
        for (final goal in goals) '${goal['name'] ?? ''}',
      ],
    );
  }

  /// 把交易改到 [target]，全部改完才刪除。可以重複執行：每次都從還沒改的開始，
  /// 已經刪掉也算完成。每一筆都附上看到的版本，別人剛改過的那一批會整批不做。
  Future<void> run(
    String? target, {
    void Function(int done, int left)? onProgress,
  }) async {
    var done = 0;
    final tried = <String>{};
    while (target != null) {
      final page = await _run(
        () => _api.transactions(categoryId: category.id, pageSize: 500),
      );
      // 手續費跟著原交易一起改，不能單獨選。
      final rows = {
        for (final row in page.items.cast<Map<dynamic, dynamic>>())
          if (row['isFxFee'] != true && !tried.contains('${row['id']}'))
            '${row['id']}': row['updatedAt'] as num? ?? 0,
      };
      if (rows.isEmpty) {
        if (page.total > 0) throw CategoryLeftOver(page.total);
        break;
      }
      onProgress?.call(done, page.total);
      await _run(
        () => _api.batchUpdateTransactions(rows, {'categoryId': target}),
      );
      tried.addAll(rows.keys);
      done += rows.length;
    }
    try {
      await _run(() => _api.deleteCategory(category.id));
    } on ApiException catch (error) {
      if (error.statusCode != 404) rethrow;
    }
  }
}
