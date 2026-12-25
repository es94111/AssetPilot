import '../../models.dart';
import 'loan_math.dart';
import 'plan_dates.dart';

num _num(dynamic v) => v is num ? v : num.tryParse('$v') ?? 0;
String _str(dynamic v) => v == null ? '' : '$v';

List<Map<String, dynamic>> planRows(List<dynamic> raw) => [
  for (final row in raw)
    if (row is Map) row.cast<String, dynamic>(),
];

/// `GET /api/goals` 的一列。
class Goal {
  Goal.fromJson(Map<String, dynamic> j)
    : id = _str(j['id']),
      name = _str(j['name']),
      target = _num(j['targetAmount']),
      targetDate = parseDay(_str(j['targetDate'])),
      startDate = parseDay(_str(j['startDate'])),
      accountId = _str(j['accountId']),
      categoryId = _str(j['categoryId']),
      saved = _num(j['contributedAmount']),
      savedAtStart = _num(j['savedAtStart'] ?? 0),
      remaining = _num(j['remainingAmount']),
      percent = _num(j['progressPercent']),
      shortfall = _num(j['shortfallAmount']),
      achieved = j['achieved'] == true,
      overdue = j['overdue'] == true,
      behind = j['behind'] == true,
      daysLeft = _num(j['daysRemaining']).toInt(),
      updatedAt = _num(j['updatedAt']);

  final String id, name, accountId, categoryId;

  /// 設定目標那天已經有多少。舊伺服器沒有、或不知道時是 0。
  final num savedAtStart;
  final num target, saved, remaining, percent, shortfall, updatedAt;
  final DateTime? targetDate, startDate;
  final bool achieved, overdue, behind;
  final int daysLeft;

  /// 沒有綁帳戶或分類，存了多少不會自己更新。
  bool get unlinked => accountId.isEmpty && categoryId.isEmpty;

  /// 每個月要存多少才來得及。達成或日期已過時是 null。
  int? get monthly =>
      achieved || daysLeft <= 0 ? null : monthlyNeeded(remaining, daysLeft);

  /// 設定目標後平均一個月存多少，帳戶原有的不算，和網頁的 `monthlyPace` 相同。
  /// 剛開始兩週還看不出來，是 null；領出來用了是負的。
  num? pace(DateTime today) {
    final start = startDate;
    if (start == null) return null;
    final days = daysBetween(start, today);
    return days < 14 ? null : (saved - savedAtStart) / days * daysPerMonth;
  }

  /// 照這個速度哪一天會存到。看不出來、沒有變多或要 50 年以上時是 null。
  DateTime? finish(DateTime today) {
    final months = monthsToReach(remaining, pace(today) ?? 0);
    return months == null ? null : addMonths(today, months);
  }

  /// 落後超過一個月該存的金額才提醒，差一點點不用擔心。
  bool get lagging {
    final from = startDate, to = targetDate;
    if (achieved || !behind || daysLeft <= 0 || from == null || to == null) {
      return false;
    }
    final months = daysBetween(from, to) / daysPerMonth;
    return shortfall > target / (months < 1 ? 1 : months);
  }

  /// 照目前速度會晚幾個月，看日曆上的月份。看不出來時是 0。
  int monthsLate(DateTime today) {
    final to = targetDate, at = finish(today);
    if (!lagging || to == null || at == null) return 0;
    final gap = (at.year - to.year) * 12 + at.month - to.month;
    return gap < 0 ? 0 : gap;
  }

  /// 寫成送出的樣子。
  Map<String, dynamic> get body => {
    'name': name,
    'targetAmount': target,
    'targetDate': targetDate == null ? '' : dayText(targetDate!),
    'accountId': accountId,
    'categoryId': categoryId,
  };

  bool same(Map<String, dynamic> body) =>
      name == body['name'] &&
      target == body['targetAmount'] &&
      _str(targetDate == null ? null : dayText(targetDate!)) ==
          body['targetDate'] &&
      accountId == _str(body['accountId']) &&
      categoryId == _str(body['categoryId']);
}

/// `GET /api/repayment-plans` 的一列。
class Loan {
  Loan.fromJson(Map<String, dynamic> j)
    : id = _str(j['id']),
      name = _str(j['name']),
      startDate = parseDay(_str(j['startDate'])),
      accountId = _str(j['accountId']),
      principal = _num(j['principal']),
      rate = _num(j['annualRatePercent']),
      periods = _num(j['periods']).toInt(),
      monthly = _num(j['monthlyPayment']),
      total = _num(j['totalPayment']),
      interest = _num(j['totalInterest']),
      valid = j['scheduleValid'] != false,
      elapsed = _num(j['elapsedPeriods']).toInt(),
      periodsLeft = _num(j['remainingPeriods']).toInt(),
      balance = _num(j['remainingBalance']),
      interestLeft = _num(j['remainingInterest']),
      nextDue = parseDay(_str(j['nextDueDate'])),
      nextPayment = _num(j['nextPaymentAmount']),
      finalDue = parseDay(_str(j['finalDueDate'])),
      done = j['scheduleComplete'] == true,
      updatedAt = _num(j['updatedAt']);

  final String id, name, accountId;

  /// 首次應繳日，之後每個月同一天。
  final DateTime? startDate;
  final num principal, rate, monthly, total, interest;
  final num balance, interestLeft, nextPayment, updatedAt;
  final int periods, elapsed, periodsLeft;

  /// 本金、利率和期數湊不出每期一樣的金額，要改過才算得出來。
  final bool valid;
  final DateTime? nextDue, finalDue;

  /// 最後一期的日期已經過了。伺服器不知道實際有沒有繳。
  final bool done;

  /// 寫成送出的樣子。
  Map<String, dynamic> get body => {
    'name': name,
    'principal': principal,
    'annualRatePercent': rate,
    'periods': periods,
    'startDate': startDate == null ? '' : dayText(startDate!),
    'accountId': accountId,
  };

  bool same(Map<String, dynamic> body) =>
      name == body['name'] &&
      principal == body['principal'] &&
      (rate - _num(body['annualRatePercent'])).abs() < .00005 &&
      periods == body['periods'] &&
      _str(startDate == null ? null : dayText(startDate!)) == body['startDate'];
}

/// `GET /api/recurring/suggestions` 的一列：看起來固定會有的交易。
class RecurringSuggestion {
  RecurringSuggestion.fromJson(Map<String, dynamic> j)
    : signature = _str(j['signature']),
      occurrences = _num(j['occurrences']).toInt(),
      prefill = Recurring.fromJson({
        'type': j['type'],
        'amount': j['amount'],
        'currency': j['currency'],
        'fxRate': j['fxRate'],
        'categoryId': j['categoryId'],
        'accountId': j['accountId'],
        'frequency': j['frequency'],
        'startDate': j['suggestedStartDate'],
        'note': j['sampleNote'],
        'isActive': true,
      }),
      amount = _num(j['suggestedAmount'] ?? j['amount']),
      categoryName = _str(j['categoryName']),
      accountName = _str(j['accountName']);

  final String signature, categoryName, accountName;
  final int occurrences;

  /// 原幣的金額。[prefill] 裡的和其他固定收支一樣是台幣。
  final num amount;
  final Recurring prefill;
}

String dayText(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';
