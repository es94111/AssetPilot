import '../../api_client.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import 'budget_math.dart';
import 'plan_dates.dart';
import 'plan_models.dart';

/// 伺服器還沒有 `/api/home` 時，用舊的 `/api/dashboard` 拼出預算頁要的數字。
///
/// 只有預算頁用。首頁還要總資產、待處理等很多舊伺服器沒有的東西，拼出來會是一堆 0，
/// 所以首頁直接說明伺服器要更新。
Future<Map<String, dynamic>> homeForBudget(
  String yearMonth, {
  required Future<List<dynamic>> budgets,
  required Future<List<dynamic>> recurring,
}) async {
  final api = ApiClient.instance;
  final (json, budgetRows, recurringRows) = await (
    api.dashboard(yearMonth),
    budgets,
    recurring,
  ).wait;
  final data = Dashboard.fromJson(json);
  final today = LedgerClock.today();
  final month = DateTime.parse('$yearMonth-01');
  final monthEnd = DateTime(month.year, month.month + 1, 0);
  final current = month.year == today.year && month.month == today.month;
  final daysLeft = current ? monthEnd.day - today.day + 1 : 0;
  final total = [for (final row in planRows(budgetRows)) Budget.fromJson(row)]
      .where((budget) => budget.isTotal)
      .firstOrNull
      ?.amount;
  var fixed = 0;
  if (current) {
    for (final row in planRows(recurringRows)) {
      final item = Recurring.fromJson(row);
      if (!item.expense || item.excludeFromStats) continue;
      final runs = item.dueBetween(today, monthEnd).length;
      fixed += (item.charge * runs).round();
    }
  }
  final left = total == null ? 0 : total - data.expense - fixed;
  // 首頁的分類是第一層，舊的儀表板給的是子分類。
  final parents = <String, Map<String, dynamic>>{};
  for (final node in data.catBreakdown) {
    final top = node.parentId.startsWith('parent-');
    final id = top ? node.categoryId : node.parentId;
    final row = parents[id] ??= {
      'categoryId': id,
      'name': top ? node.name : node.parentName,
      'color': top ? node.color : node.parentColor,
      'amount': 0 as num,
    };
    row['amount'] = (row['amount'] as num) + node.total;
  }
  return {
    'today': LedgerDate.ymd(today),
    'yearMonth': yearMonth,
    'current': current,
    'daysLeft': daysLeft,
    'income': data.income,
    'expense': data.expense,
    'net': data.net,
    'categories': [...parents.values],
    if (total != null)
      'budget': {
        'total': total,
        'fixedLeft': fixed,
        'left': left,
        'perDay': daysLeft > 0 ? left / daysLeft : null,
      },
  };
}
