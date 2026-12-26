// 規劃區測試共用的資料：分類、帳戶、預算、固定收支、目標、貸款。
import 'package:assetpilot/screens/plan/loan_math.dart';

import '../home/fixture.dart';

Json category(String id, String name, {String parent = '', String? type}) => {
  'id': id,
  'name': name,
  'type': type ?? 'expense',
  'color': _colors[parent.isEmpty ? id : parent] ?? '#64748b',
  'parentId': parent,
};

const _colors = {
  'live': '#06b6d4',
  'food': '#ef4444',
  'fun': '#8b5cf6',
  'move': '#f97316',
  'shop': '#eab308',
  'learn': '#3b82f6',
  'health': '#ec4899',
  'pay': '#10b981',
};

final planCategories = [
  category('live', '居住'),
  category('rent', '房租', parent: 'live'),
  category('phone', '電話網路', parent: 'live'),
  category('food', '餐飲'),
  category('out', '外食', parent: 'food'),
  category('fun', '娛樂'),
  category('gym', '運動', parent: 'fun'),
  category('stream', '影音訂閱', parent: 'fun'),
  category('move', '交通'),
  category('car', '汽車', parent: 'move'),
  category('shop', '購物'),
  category('learn', '教育'),
  category('course', '線上課程', parent: 'learn'),
  category('health', '醫療'),
  category('other', '其他'),
  category('pay', '薪資', type: 'income'),
  category('salary', '薪水', parent: 'pay', type: 'income'),
];

Json account(
  String id,
  String name, {
  num balance = 0,
  String currency = 'TWD',
  String kind = 'bank',
  bool active = true,
  num fee = 0,
}) => {
  'id': id,
  'name': name,
  'category': kind,
  'balance': balance,
  'currency': currency,
  'initialBalance': 0,
  'twdAccumulated': balance,
  'excludeFromTotal': false,
  'isActive': active,
  'overseasFeeRate': fee,
};

final planAccounts = [
  account('bank', '玉山銀行', balance: 182400),
  account('trip', '旅行基金', balance: 45000),
  account('card', '現金回饋卡', kind: 'credit_card', fee: 1.5),
  account('usd', '美元帳戶', balance: 2300, currency: 'USD'),
  account('old', '舊信用卡', kind: 'credit_card', active: false),
];

Json budget(String id, String? category, num amount, num used) => {
  'id': id,
  'categoryId': category,
  'amount': amount,
  'used': used,
  'yearMonth': '2026-12',
  'updatedAt': 1000,
};

List<Json> planBudgets() => [
  budget('b0', null, 45000, 35237),
  budget('b1', 'live', 20000, 19449),
  budget('b2', 'food', 9000, 9194),
  budget('b3', 'out', 3000, 2700),
  budget('b4', 'fun', 2500, 1456),
  budget('b5', 'move', 1500, 965),
  budget('b6', 'shop', 4000, 921),
];

Json rule(
  String id,
  String note,
  num amount,
  String category,
  String account,
  String start, {
  String type = 'expense',
  String frequency = 'monthly',
  String last = '',
  String next = '',
  Json more = const {},
}) => {
  'id': id,
  'type': type,
  'amount': amount,
  'currency': 'TWD',
  'fxRate': '1',
  'fxFee': 0,
  'categoryId': category,
  'accountId': account,
  'frequency': frequency,
  'startDate': start,
  'lastGenerated': last.isEmpty ? null : last,
  'nextDate': next.isEmpty ? start : next,
  'note': note,
  'isActive': true,
  'excludeFromStats': false,
  'needsAttention': false,
  'updatedAt': 1000,
  ...more,
};

List<Json> planRules() => [
  rule(
    'r1',
    '房租',
    18000,
    'rent',
    'bank',
    '2026-01-05',
    last: '2026-12-05',
    next: '2027-01-05',
  ),
  rule(
    'r2',
    '健身房',
    1200,
    'gym',
    'card',
    '2026-03-28',
    last: '2026-11-28',
    next: '2026-12-28',
  ),
  rule(
    'r3',
    '',
    390,
    'stream',
    'card',
    '2026-05-03',
    last: '2026-12-03',
    next: '2027-01-03',
  ),
  rule(
    'r4',
    'ChatGPT Plus',
    640,
    'course',
    'card',
    '2026-02-09',
    last: '2026-12-09',
    next: '2027-01-09',
    more: {'currency': 'USD', 'fxRate': '32', 'fxFee': 10},
  ),
  rule(
    'r5',
    '汽車保險',
    14600,
    'car',
    'bank',
    '2026-03-12',
    frequency: 'yearly',
    last: '2026-03-12',
    next: '2027-03-12',
  ),
  rule(
    'r6',
    '薪水',
    68500,
    'salary',
    'bank',
    '2026-01-05',
    type: 'income',
    last: '2026-12-05',
    next: '2027-01-05',
  ),
  rule(
    'r7',
    '第四台',
    520,
    'phone',
    'gone',
    '2026-01-20',
    last: '2026-11-20',
    next: '2026-12-20',
    more: {'needsAttention': true},
  ),
  rule(
    'r8',
    '英文家教',
    2400,
    'learn',
    'bank',
    '2026-06-01',
    last: '2026-10-01',
    next: '2026-11-01',
    more: {'isActive': false},
  ),
];

Json goal(
  String id,
  String name,
  num target,
  num saved,
  String date, {
  String? accountId = 'trip',
  String? categoryId,
  String start = '2026-06-24',
  num shortfall = 0,
}) {
  final days = DateTime.parse(date).difference(DateTime(2026, 12, 24)).inDays;
  final achieved = saved >= target;
  return {
    'id': id,
    'name': name,
    'targetAmount': target,
    'contributedAmount': saved,
    'remainingAmount': achieved ? 0 : target - saved,
    'progressPercent': achieved ? 100 : (saved * 1000 / target).round() / 10,
    'expectedAmount': saved + shortfall,
    'shortfallAmount': shortfall,
    'behind': shortfall > 0,
    'achieved': achieved,
    'overdue': !achieved && days < 0,
    'daysRemaining': days < 0 ? 0 : days,
    'targetDate': date,
    'startDate': start,
    'accountId': accountId,
    'categoryId': categoryId,
    'savedAtStart': 0,
    'createdAt': 1000,
    'updatedAt': 1000,
  };
}

List<Json> planGoals() => [
  goal('g1', '日本旅行', 60000, 45000, '2027-05-24'),
  goal(
    'g2',
    '換車頭期款',
    300000,
    62000,
    '2027-12-31',
    accountId: 'bank',
    shortfall: 37000,
  ),
  goal('g3', '緊急預備金', 180000, 182400, '2026-12-31', accountId: 'bank'),
];

/// 伺服器算好的貸款內容。
Json loan(
  String id,
  String name,
  num principal,
  num rate,
  int periods,
  String start, {
  required int elapsed,
  String? next,
  required String last,
}) {
  final schedule = LoanSchedule.of(
    principal: principal,
    annualRate: rate,
    periods: periods,
  );
  final rows = schedule?.payments ?? const <LoanPayment>[];
  num rest(num Function(LoanPayment) of) =>
      rows.skip(elapsed).fold<num>(0, (sum, row) => sum + of(row));
  return {
    'id': id,
    'name': name,
    'startDate': start,
    'accountId': 'bank',
    'principal': principal,
    'annualRatePercent': rate,
    'periods': periods,
    'monthlyPayment': schedule?.monthly ?? 0,
    'totalPayment': schedule?.total ?? 0,
    'totalInterest': schedule?.interest ?? 0,
    'scheduleValid': schedule != null,
    'elapsedPeriods': elapsed,
    'remainingPeriods': periods - elapsed,
    'remainingBalance': schedule == null
        ? principal
        : elapsed == 0
        ? principal
        : rows[elapsed - 1].balance,
    'remainingInterest': rest((row) => row.interest),
    'nextDueDate': next,
    'nextPaymentAmount': elapsed < rows.length ? rows[elapsed].payment : 0,
    'finalDueDate': last,
    'scheduleComplete': elapsed >= periods,
    'progressPercent': elapsed / periods * 100,
    'updatedAt': 1000,
  };
}

List<Json> planLoans() => [
  loan(
    'l1',
    '車貸',
    500000,
    3,
    60,
    '2026-01-05',
    elapsed: 12,
    next: '2027-01-05',
    last: '2030-12-05',
  ),
];

/// 兩筆日期過了還沒記：外送訂閱漏了兩期，停車費漏了一期。
List<Json> missedRules() => [
  rule(
    'm1',
    '外送訂閱',
    99,
    'out',
    'card',
    '2026-08-20',
    last: '2026-10-20',
    next: '2026-11-20',
  ),
  rule(
    'm2',
    '停車費',
    3200,
    'car',
    'bank',
    '2026-09-22',
    last: '2026-11-22',
    next: '2026-12-22',
  ),
];
