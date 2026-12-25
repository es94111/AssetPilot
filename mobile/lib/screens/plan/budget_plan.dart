import 'package:flutter/foundation.dart' hide Category;

import '../../models.dart';
import 'budget_history.dart';
import 'budget_math.dart';
import 'budget_save.dart';
import 'budget_source.dart';
import 'plan_amount.dart';

/// 設定預算時的一列。總預算的 [id] 是空字串。
class PlanRow {
  PlanRow(this.id, this.category, this.parent, this.before, this.past)
    : amount = PlanAmount(value: before);

  final String id;
  final Category? category, parent;

  /// 帳上現在是多少，沒有設過是 null。別的裝置改過、使用者看過以後會換成新的。
  num? before;

  /// 前三個月花了多少，由近到遠；子分類沒有這份資料。
  final List<num> past;
  final PlanAmount amount;

  bool get child => parent != null;
}

/// 設定整個月預算的內容：每一列的金額、從哪裡帶入、最後要改哪些。
class BudgetPlan extends ChangeNotifier {
  BudgetPlan(this.data, this.history, {required this.withCategories}) {
    final own = {for (final b in data.budgets) b.categoryId ?? '': b.amount};
    PlanRow row(String id, [Category? category]) => PlanRow(
      id,
      category,
      data.categories[category?.parentId],
      own[id],
      history.of(id, child: category != null && !category.isParent),
    );
    final parents = data.categories.values
        .where((c) => c.isParent && c.type == 'expense')
        .map((c) => row(c.id, c))
        .toList();
    num weight(PlanRow row) =>
        (row.before ?? 0) + row.past.fold<num>(0, (sum, v) => sum + v);
    parents.sort((a, b) => weight(b).compareTo(weight(a)));
    rows = [
      row(''),
      for (final parent in parents) ...[
        parent,
        // 子分類的預算原本有設才列出來，不然清單會太長。
        for (final id in own.keys)
          if (data.categories[id]?.parentId == parent.id)
            row(id, data.categories[id]),
      ],
    ];
    for (final row in rows) {
      row.amount.addListener(notifyListeners);
    }
  }

  final BudgetMonth data;
  final BudgetHistory history;
  late final List<PlanRow> rows;

  /// 也要設各分類，不只總額。
  bool withCategories;

  /// 金額從哪裡帶入，null 是沿用現在的預算。
  BudgetBasis? basis;

  @override
  void dispose() {
    for (final row in rows) {
      row.amount.dispose();
    }
    super.dispose();
  }

  PlanRow get total => rows.first;
  Iterable<PlanRow> get shown => withCategories ? rows : rows.take(1);

  void setScope(bool categories) {
    withCategories = categories;
    notifyListeners();
  }

  void setBasis(BudgetBasis? next) {
    basis = next;
    for (final row in rows) {
      final value = next == null || row.child
          ? row.before
          : suggestBudget(next, row.past);
      value == null
          ? row.amount.clearAmount()
          : row.amount.setAmount(plainNumber(value));
    }
  }

  /// 照某一種來源，整個月會是多少。
  int? preview(BudgetBasis basis) => suggestBudget(basis, history.of(''));

  /// 各分類合計。父分類有設時，底下的子分類不再加一次。
  num get categorySum {
    final own = {
      for (final row in rows.skip(1))
        if (row.amount.value != null) row.id,
    };
    return rows
        .skip(1)
        .where((row) => !own.contains(row.parent?.id))
        .fold<num>(0, (sum, row) => sum + (row.amount.value ?? 0));
  }

  /// 打到一半算不出來的那一列。
  PlanRow? get broken => shown
      .where((r) => r.amount.amount.isNotEmpty && (r.amount.value ?? 0) <= 0)
      .firstOrNull;

  PlanRow row(String id) => rows.firstWhere((row) => row.id == id);

  /// 帳上變成 [now] 了。[take] 是連要存的金額也改用它。
  void refresh(Map<String, num?> now, {bool take = false}) {
    for (final MapEntry(:key, :value) in now.entries) {
      final changed = row(key)..before = value;
      if (!take) continue;
      value == null
          ? changed.amount.clearAmount()
          : changed.amount.setAmount(plainNumber(value));
    }
    notifyListeners();
  }

  /// 真的要改的。只設總額時，不動原本的分類預算。
  List<BudgetChange> get changes => [
    for (final row in shown)
      if (row.amount.value?.round() != row.before)
        BudgetChange(row.id, row.before, row.amount.value?.round()),
  ];
}
