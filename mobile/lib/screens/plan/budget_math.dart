import '../../models.dart';
import 'plan_dates.dart';

extension BudgetKind on Budget {
  /// 沒有指定分類的是總預算，已經包含所有分類。
  bool get isTotal => (categoryId ?? '').isEmpty;
  num get left => amount - used;
}

/// 整個月的預算與已花，同一筆支出只算一次。規則和網頁的 `lib/budgetTotals.ts` 相同：
/// 有總預算時只看總預算；沒有時才把各分類加起來，父分類已經包含子分類，
/// 兩個都設時只算父分類。
({num amount, num used}) budgetTotals(
  Iterable<Budget> budgets,
  Map<String, Category> categories,
) {
  final counted = budgets.any((b) => b.isTotal)
      ? budgets.where((b) => b.isTotal)
      : topBudgets(budgets, categories);
  return (
    amount: counted.fold<num>(0, (sum, b) => sum + b.amount),
    used: counted.fold<num>(0, (sum, b) => sum + b.used),
  );
}

/// 分類預算裡，父分類沒有另外設預算的那些。加總時只能用這些。
Iterable<Budget> topBudgets(
  Iterable<Budget> budgets,
  Map<String, Category> categories,
) {
  final own = {
    for (final b in budgets)
      if (!b.isTotal) b.categoryId!,
  };
  return budgets.where(
    (b) => !b.isTotal && !own.contains(categories[b.categoryId]?.parentId),
  );
}

/// 一個分類花得怎麼樣。
enum BudgetPace {
  /// 沒有超過平均進度太多。
  steady,

  /// 還沒超出，但比平均進度快 10 個百分點以上，而且照這樣月底會超出。
  fast,

  /// 還沒超出，但扣掉還沒付的固定支出就不夠了。
  short,
  over,

  /// 剛好用完。
  done,

  /// 主要是固定支出，不比進度。
  fixed,
}

/// 比平均進度快多少才提醒。
const _tolerance = .1;

/// 月初幾天的花費說明不了什麼，從這天起才提醒花得快。
const _steadyDay = 5;

final _fixedName = RegExp('房租|房貸|租金|保險|保費|車貸|學貸|貸款|管理費');

class BudgetLine {
  BudgetLine({
    required this.budget,
    required this.category,
    required this.parent,
    this.nested = false,
    this.paid = 0,
    this.due = 0,
    this.dueAmount = 0,
    this.paidAmount = 0,
    this.day,
    this.days = 30,
  });

  final Budget budget;
  final Category? category;
  final Category? parent;

  /// 父分類也有設預算，這一列的花費已經算在父分類裡。
  final bool nested;

  /// 這個月的固定支出已經入帳幾筆、還有幾筆、還有多少錢。
  final int paid, due;
  final num dueAmount;

  /// 這個月已經入帳的固定支出。
  final num paidAmount;

  /// 今天是幾號，看過去的月份時是 null。
  final int? day;
  final int days;

  /// 今天在這個月的位置。
  double? get today => day == null ? null : day! / days;

  double get spent => budget.progress;

  /// 照目前的速度，月底會花多少。已經入帳的固定支出不會再付一次，不能拿來推估。
  num get _monthEnd {
    final loose = budget.used - _paid;
    return _paid + dueAmount + loose / day! * days;
  }

  num get _paid => paidAmount < budget.used ? paidAmount : budget.used;

  /// 照這個速度會超出多少。
  int get excess => (_monthEnd - budget.amount).round();

  /// 過了幾天，看得出速度了。
  bool get steady => day != null && day! >= _steadyDay;

  /// 還沒付的固定支出會超出多少。
  num get lacking => dueAmount - budget.left;

  bool get warn => switch (pace) {
    BudgetPace.over || BudgetPace.short || BudgetPace.fast => true,
    _ => false,
  };

  /// 用了百分之幾。只超出一點不寫 100%，只差一點也不寫 100%。
  int get percent {
    final value = budget.amount > 0 ? (spent * 100).round() : 100;
    if (budget.left < 0) return value < 101 ? 101 : value;
    return budget.left > 0 && value > 99 ? 99 : value;
  }

  /// 判斷和網頁的 `lib/budgetPlan.ts` 相同。
  late final BudgetPace pace = () {
    final left = budget.left, day = this.day;
    if (left < 0) return BudgetPace.over;
    if (day == null) return left == 0 ? BudgetPace.done : BudgetPace.steady;
    if (left < dueAmount) return BudgetPace.short;
    if (left == 0) return BudgetPace.done;
    // 七成以上是固定支出時，月初一次扣完也不算花得快。
    if (_fixedName.hasMatch(category?.name ?? '') ||
        _paid + dueAmount >= budget.amount * .7) {
      return BudgetPace.fixed;
    }
    return steady &&
            day < days &&
            spent > today! + _tolerance &&
            _monthEnd.round() > budget.amount
        ? BudgetPace.fast
        : BudgetPace.steady;
  }();
}

/// 把預算排好：需要看的在最前面，固定支出在最後，其他由大到小；
/// 子分類跟在父分類後面。
List<BudgetLine> budgetLines({
  required Iterable<Budget> budgets,
  required Map<String, Category> categories,
  required Iterable<Recurring> recurring,
  required DateTime month,
  DateTime? today,
}) {
  final own = {
    for (final b in budgets)
      if (!b.isTotal) b.categoryId!,
  };
  final end = DateTime(month.year, month.month + 1, 0);
  final lines = [
    for (final budget in budgets)
      if (!budget.isTotal)
        _line(budget, categories, recurring, month, end, today?.day, own),
  ];
  int rank(BudgetLine line) => switch (line.pace) {
    BudgetPace.over => 0,
    BudgetPace.short => 1,
    BudgetPace.fast => 2,
    BudgetPace.fixed => 4,
    _ => 3,
  };
  int compare(BudgetLine a, BudgetLine b) {
    final byPace = rank(a).compareTo(rank(b));
    if (byPace != 0) return byPace;
    final byAmount = b.budget.amount.compareTo(a.budget.amount);
    return byAmount != 0 ? byAmount : a.budget.id.compareTo(b.budget.id);
  }

  final sorted = [...lines]..sort(compare);
  return [
    for (final line in sorted)
      if (!line.nested) ...[
        line,
        for (final child in sorted)
          if (child.nested && child.category?.parentId == line.category?.id)
            child,
      ],
  ];
}

BudgetLine _line(
  Budget budget,
  Map<String, Category> categories,
  Iterable<Recurring> recurring,
  DateTime month,
  DateTime end,
  int? day,
  Set<String> own,
) {
  final category = categories[budget.categoryId];
  var paid = 0, due = 0;
  num dueAmount = 0, paidAmount = 0;
  for (final item in recurring) {
    if (!item.expense || item.excludeFromStats) continue;
    final inside =
        item.categoryId == budget.categoryId ||
        categories[item.categoryId]?.parentId == budget.categoryId;
    if (!inside) continue;
    final posted = item.postedIn(month);
    final left = day == null ? 0 : item.dueBetween(month, end).length;
    paid += posted;
    due += left;
    dueAmount += item.charge * left;
    paidAmount += item.charge * posted;
  }
  return BudgetLine(
    budget: budget,
    category: category,
    parent: categories[category?.parentId],
    nested: own.contains(category?.parentId),
    paid: paid,
    due: due,
    dueAmount: dueAmount,
    paidAmount: paidAmount,
    day: day,
    days: end.day,
  );
}

/// 沒有設預算的分類這個月花了多少。
class UnbudgetedSpend {
  const UnbudgetedSpend({
    required this.id,
    required this.name,
    required this.color,
    required this.amount,
    this.partial = false,
  });

  /// 沒有分類的支出是空字串，不能設預算。
  final String id;
  final String name, color;
  final num amount;

  /// 底下有子分類已經設了預算，[amount] 是扣掉以後的。
  final bool partial;
}

/// [spending] 是父分類這個月的花費，已經包含子分類。
List<UnbudgetedSpend> unbudgeted({
  required Iterable<({String id, String name, String color, num amount})>
  spending,
  required Iterable<Budget> budgets,
  required Map<String, Category> categories,
}) {
  final own = {
    for (final b in budgets)
      if (!b.isTotal) b.categoryId!,
  };
  final rows = <UnbudgetedSpend>[];
  for (final item in spending) {
    if (own.contains(item.id)) continue;
    // 沒有分類的編號是空字串，和最上層分類的 parentId 一樣，不能拿來比。
    final children = budgets.where(
      (b) =>
          !b.isTotal &&
          item.id.isNotEmpty &&
          categories[b.categoryId]?.parentId == item.id,
    );
    final amount =
        item.amount - children.fold<num>(0, (sum, b) => sum + b.used);
    if (amount.round() <= 0) continue;
    rows.add(
      UnbudgetedSpend(
        id: item.id,
        name: item.name,
        color: item.color,
        amount: amount,
        partial: children.isNotEmpty,
      ),
    );
  }
  return rows..sort((a, b) => b.amount.compareTo(a.amount));
}

// ── 建議的金額 ───────────────────────────────────────────────

/// 設定預算時，金額從哪裡來。
enum BudgetBasis {
  /// 近三個月排在中間的數字，一次大筆支出不會把它拉高。
  usual,
  lastMonth,
  average,
  blank,
}

/// [months] 由近到遠，沒有紀錄的月份不要放進來。沒有資料或都是零時是 null，不猜。
int? suggestBudget(BudgetBasis basis, List<num> months) {
  if (months.isEmpty) return null;
  final num value;
  switch (basis) {
    case BudgetBasis.blank:
      return null;
    case BudgetBasis.lastMonth:
      value = months.first;
    case BudgetBasis.average:
      value = months.fold<num>(0, (sum, v) => sum + v) / months.length;
    case BudgetBasis.usual:
      final sorted = [...months]..sort();
      final middle = sorted.length ~/ 2;
      value = sorted.length.isOdd
          ? sorted[middle]
          : (sorted[middle - 1] + sorted[middle]) / 2;
  }
  if (value <= 0) return null;
  // 四捨五入到百位，小於 100 的到十位。
  final step = value < 100 ? 10 : 100;
  final steps = (value / step).round();
  return (steps < 1 ? 1 : steps) * step;
}
