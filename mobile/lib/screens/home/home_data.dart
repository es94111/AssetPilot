import '../../home_preferences.dart';
import '../../models.dart';

num _num(dynamic v) => v is num ? v : num.tryParse('$v') ?? 0;
String _str(dynamic v) => v == null ? '' : '$v';
DateTime? _date(dynamic v) => DateTime.tryParse(_str(v));
Map<String, dynamic>? _map(dynamic v) =>
    v is Map ? v.cast<String, dynamic>() : null;
List<Map<String, dynamic>> _rows(dynamic v) =>
    v is List ? [for (final e in v) ?_map(e)] : const [];

/// `GET /api/home`：首頁一個月要用的全部數字。
class HomeData {
  HomeData.fromJson(Map<String, dynamic> j)
    : today = DateTime.parse(j['today'] as String),
      hour = _num(j['hour']).toDouble(),
      month = DateTime.parse('${j['yearMonth']}-01'),
      current = j['current'] == true,
      daysLeft = _num(j['daysLeft']).toInt(),
      income = _num(j['income']),
      expense = _num(j['expense']),
      net = _num(j['net']),
      expenseAfterToday = _num(j['expenseAfterToday']),
      budget = switch (_map(j['budget'])) {
        final b? => HomeBudget.fromJson(b),
        null => null,
      },
      previousExpense = switch (_map(j['previous'])) {
        final p? => _num(p['expense']),
        null => null,
      },
      previousIncome = switch (_map(j['previous'])) {
        final p? => _num(p['income']),
        null => null,
      },
      daily = _numbers(j['daily']),
      previousDaily = _numbers(j['previousDaily']),
      expenseCategories = [
        for (final c in _rows(j['categories'])) HomeCategory.fromJson(c),
      ],
      incomeCategories = [
        for (final c in _rows(j['incomeCategories'])) HomeCategory.fromJson(c),
      ],
      recent = [for (final t in _rows(j['recent'])) HomeTxn.fromJson(t)],
      upcoming = HomeUpcoming.fromJson(_map(j['upcoming']) ?? const {}),
      worth = HomeWorth.fromJson(_map(j['netWorth']) ?? const {}),
      todo = HomeTodo.fromJson(_map(j['todo']) ?? const {}),
      layout = HomeLayoutPreference.tryParse(j['layout']);

  static List<num> _numbers(dynamic v) =>
      v is List ? [for (final e in v) _num(e)] : const [];

  /// 帳本時區的今天與現在幾點（有小數）。
  final DateTime today;
  final double hour;

  /// 這份資料是哪個月，1 號。
  final DateTime month;
  final bool current;

  /// 到月底還有幾天，含今天。
  final int daysLeft;
  final num income, expense, net;

  /// [expense] 裡日期在今天之後的部分，不在 [daily] 裡。
  final num expenseAfterToday;
  final HomeBudget? budget;

  /// 上個月同期的支出；過去的月份是前一個月整月。
  final num? previousExpense, previousIncome;

  /// 每天的支出，第一個是 1 號，本月到今天為止。
  final List<num> daily, previousDaily;
  final List<HomeCategory> expenseCategories, incomeCategories;
  final List<HomeTxn> recent;
  final HomeUpcoming upcoming;
  final HomeWorth worth;
  final HomeTodo todo;
  final HomeLayoutPreference? layout;

  /// 這個月一筆收支都沒有。
  bool get empty => income == 0 && expense == 0;

  /// 上個月有沒有紀錄。沒有就不比，不然每一類都是「多」。
  bool get hasPrevious =>
      (previousExpense ?? 0) != 0 || (previousIncome ?? 0) != 0;

  /// 完全沒有資料：沒記過帳，也沒有餘額或排定的收支。規則和網頁的首頁相同。
  bool get fresh =>
      current &&
      empty &&
      recent.isEmpty &&
      !hasPrevious &&
      upcoming.items.isEmpty &&
      worth.none;

  /// 桌面小工具用的摘要，和舊的 `/api/dashboard` 同樣的算法。
  Dashboard toDashboard() => Dashboard(
    yearMonth: '${month.year}-${month.month.toString().padLeft(2, '0')}',
    income: income,
    expense: expense,
    net: net,
    todayExpense: current && daily.length >= today.day
        ? daily[today.day - 1]
        : 0,
    bankBalance: worth.cash + worth.debt,
    stockMarketValue: worth.stocks,
    catBreakdown: const [],
    recent: [for (final row in recent) row.txn],
  );
}

class HomeBudget {
  HomeBudget.fromJson(Map<String, dynamic> j)
    : total = _num(j['total']),
      fixedLeft = _num(j['fixedLeft']),
      left = _num(j['left']),
      perDay = j['perDay'] == null ? null : _num(j['perDay']);

  final num total;

  /// 到月底以前還沒扣的固定支出。
  final num fixedLeft;

  /// 總預算 − 已花 − 固定支出，可以是負的。
  final num left;
  final num? perDay;
}

class HomeCategory {
  HomeCategory.fromJson(Map<String, dynamic> j)
    : id = _str(j['categoryId']),
      name = _str(j['name']),
      color = _str(j['color']),
      amount = _num(j['amount']),
      previous = _num(j['previous']);

  /// 沒有分類的支出是空字串。
  final String id;
  final String name, color;
  final num amount, previous;
}

/// 最近交易的一列，比 [Txn] 多了畫圖示與次行要的名稱。
class HomeTxn {
  HomeTxn.fromJson(Map<String, dynamic> j)
    : txn = Txn.fromJson(j),
      parent = _str(j['parentCategoryName']),
      color = _str(j['categoryColor']),
      account = _str(j['accountName']);

  final Txn txn;
  final String parent, color, account;
}

class HomeUpcoming {
  HomeUpcoming.fromJson(Map<String, dynamic> j)
    : days = j['days'] == null ? 7 : _num(j['days']).toInt(),
      expense = _num(j['expense']),
      income = _num(j['income']),
      items = [
        for (final item in _rows(j['items']))
          if (_date(item['date']) case final date?)
            HomeUpcomingItem.fromJson(item, date),
      ]..sort(HomeUpcomingItem.compare);

  final int days;
  final num expense, income;
  final List<HomeUpcomingItem> items;
}

class HomeUpcomingItem {
  HomeUpcomingItem.fromJson(Map<String, dynamic> j, this.date)
    : daysAway = _num(j['daysAway']).toInt(),
      title = _str(j['title']),
      income = j['type'] == 'income',
      amount = _num(j['amount']),
      account = _str(j['accountName']);

  /// 同一天收入在前、支出在後，同類照金額大到小，和固定收支頁相同。
  static int compare(HomeUpcomingItem a, HomeUpcomingItem b) {
    final byDate = a.date.compareTo(b.date);
    if (byDate != 0) return byDate;
    if (a.income != b.income) return a.income ? -1 : 1;
    return b.amount.compareTo(a.amount);
  }

  final DateTime date;
  final int daysAway;
  final String title, account;
  final bool income;
  final num amount;
}

/// 現在的總資產，台幣。
class HomeWorth {
  HomeWorth.fromJson(Map<String, dynamic> j)
    : total = _num(j['total']),
      cash = _num(j['cash']),
      stocks = _num(j['stocks']),
      debt = _num(j['debt']),
      unpriced = _num(j['unpricedStocks']).toInt(),
      missingRates = [
        for (final code in (j['missingRates'] as List? ?? const [])) '$code',
      ];

  /// [debt] 是信用卡欠款，負數。
  final num total, cash, stocks, debt;

  /// 幾檔持股沒有股價、哪些幣別沒有匯率，都沒有算進 [total]。
  final int unpriced;
  final List<String> missingRates;

  bool get complete => unpriced == 0 && missingRates.isEmpty;

  /// 一塊錢、一檔股票都沒有。
  bool get none =>
      complete && total == 0 && cash == 0 && stocks == 0 && debt == 0;
}

class HomeTodo {
  HomeTodo.fromJson(Map<String, dynamic> j)
    : invoices = _num(j['invoices']).toInt(),
      uncategorized = _num(j['uncategorized']).toInt(),
      recurring = _num(j['recurring']).toInt(),
      shortfall = _date(_map(j['shortfall'])?['date']),
      shortfallBalance = _num(_map(j['shortfall'])?['balance']);

  final int invoices, uncategorized, recurring;

  /// 銀行餘額第一次變成負數的那一天。
  final DateTime? shortfall;
  final num shortfallBalance;
}

/// `GET /api/net-worth`：每個月底的總資產。
class HomeWorthPoint {
  HomeWorthPoint.fromJson(Map<String, dynamic> j)
    : date = DateTime.parse(j['date'] as String),
      total = _num(j['total']),
      complete = j['complete'] != false;

  final DateTime date;
  final num total;

  /// 有股票或幣別缺當時的價格時是 false，[total] 不能拿來比。
  final bool complete;

  static List<HomeWorthPoint> list(Map<String, dynamic> j) => [
    for (final p in _rows(j['points'])) HomeWorthPoint.fromJson(p),
  ];
}

/// `GET /api/goals` 的一列。
class HomeGoal {
  HomeGoal.fromJson(Map<String, dynamic> j)
    : name = _str(j['name']),
      target = _num(j['targetAmount']),
      saved = _num(j['contributedAmount']),
      percent = _num(j['progressPercent']),
      achieved = j['achieved'] == true,
      behind = j['behind'] == true || j['overdue'] == true,
      targetDate = _date(j['targetDate']);

  final String name;
  final num target, saved, percent;
  final bool achieved, behind;
  final DateTime? targetDate;
}
