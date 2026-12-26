// 規劃區測試共用的假伺服器：預算、固定收支、目標、貸款都會真的改，
// 還能模擬「有做完但沒收到回應」。日期固定在 2026/12/24。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/plan/plan_dates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../home/fixture.dart';
import 'plan_data.dart';

export '../home/fixture.dart' show Json, demo, reply;
export 'plan_data.dart';

/// 預算、固定收支、目標、貸款都存在記憶體裡的伺服器。
class PlanServer extends FakeHomeServer {
  /// 自己在「我們家」是檢視者。
  List<Json> get ledgers => [
    for (final (id, name, role) in [
      ('personal:test', 'Personal', 'owner'),
      ('family', '我們家', 'viewer'),
    ])
      {
        'id': id,
        'name': name,
        'isShared': role == 'viewer',
        'isPersonal': role == 'owner',
        'role': role,
        'memberCount': role == 'viewer' ? 2 : 1,
      },
  ];

  PlanServer() {
    home['categories'] = _named(home['categories'] as List);
    past['categories'] = _named(past['categories'] as List);
  }

  /// 過去的月份，沒有寫的用 [past] 改月份。
  late final months = <String, Json>{'2026-11': past};

  Json _older(String month) => {
    ...past,
    'yearMonth': month,
    'categories': [
      for (final row in past['categories'] as List)
        {...row as Json, 'amount': (row['amount'] as num) * .9},
    ],
  };

  /// 示範資料的分類編號每個月不同，統一換成這裡的。
  static List<Object?> _named(List rows) => [
    for (final row in rows.cast<Json>())
      {
        ...row,
        'categoryId': planCategories.firstWhere(
          (c) => c['name'] == row['name'] && c['parentId'] == '',
          orElse: () => {'id': 'other'},
        )['id'],
      },
  ];

  /// 有給月份的是那個月的預算；沒有的月份是空的。
  late final budgets = <String, List<Json>>{'2026-12': planBudgets()};
  List<Json> rules = planRules(), goals = planGoals(), loans = planLoans();
  List<Json> suggestions = [];
  List<Json> categories = planCategories, accounts = planAccounts;

  /// 做完了但回應不見，例如 `POST /api/goals`。只發生一次。
  final lost = <String>{};

  /// 做完這一步就斷線。
  String? dropAfter;

  /// 做完了但回這個，例如中間的代理回的網頁。只發生一次。
  final garbled = <String, http.Response>{};

  /// 收到以後先等著，例如帳本正在匯入。
  final holds = <String, Completer<void>>{};

  /// 金額或匯率不對，補記時跳過的固定收支。
  final unpostable = <String>{};

  /// 補記以前，權限檢查就先自動補好了，所以回 0 筆。
  bool postsFirst = false;

  /// 直接回這個狀態，例如 `PUT /api/goals/g1`。只發生一次。
  final refused = <String, (int, Json)>{};
  int _clock = 2000, _ids = 0;

  /// 認得 clientRef，同一個再送一次不會多一筆。關掉就是舊的伺服器。
  bool knowsRefs = true;
  final _refs = <String, String>{};

  /// 還在路上的新增：先回 504，下一次寫入送到之前才寫好。
  bool delayFirst = false;
  void Function()? _late;

  /// 這個請求到伺服器的前一刻，別的裝置先做了什麼。只發生一次。
  final beforeWrite = <String, void Function()>{};

  /// 和伺服器一樣，有送版本才核對。
  bool _stale(http.Request request, Json row) {
    if (request.body.isEmpty) return false;
    final version = (jsonDecode(request.body) as Json)['expectedUpdatedAt'];
    return version != null && version != row['updatedAt'];
  }

  http.Response get _conflict =>
      reply({'error': '此筆已被其他裝置修改', 'code': 'OptimisticLockConflict'}, 409);

  void start() {
    install();
    LedgerClock.reset();
    // 世界上大部分的時區這時都是 24 日，測試不受電腦的時區影響。
    LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 24, 12);
    LedgerClock.tick();
    addTearDown(() {
      LedgerClock.overrideUtcNow = null;
      LedgerClock.reset();
    });
  }

  List<Json> _table(String name) => switch (name) {
    'recurring' => rules,
    'goals' => goals,
    _ => loans,
  };

  /// 存進去的內容補上伺服器會算的欄位。
  Json _stored(String name, String id, Json body) => switch (name) {
    'recurring' => {
      ...rule(
        id,
        '${body['note']}',
        (body['amount'] as num) * (body['fxRate'] as num? ?? 1),
        '${body['categoryId']}',
        '${body['accountId']}',
        '${body['startDate']}',
      ),
      'type': body['type'],
      'currency': body['currency'],
      'fxRate': '${body['fxRate'] ?? 1}',
      'fxFee': body['fxFee'] ?? 0,
      'frequency': body['frequency'],
      'excludeFromStats': body['excludeFromStats'],
    },
    'goals' => goal(
      id,
      '${body['name']}',
      body['targetAmount'] as num,
      0,
      '${body['targetDate']}',
      accountId: body['accountId'] as String?,
      categoryId: body['categoryId'] as String?,
      start: '2026-12-24',
    ),
    _ => loan(
      id,
      '${body['name']}',
      body['principal'] as num,
      body['annualRatePercent'] as num,
      body['periods'] as int,
      '${body['startDate']}',
      elapsed: 0,
      next: '${body['startDate']}',
      last: '${body['startDate']}',
    )..['accountId'] = body['accountId'],
  }..['updatedAt'] = ++_clock;

  @override
  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    if (down || broken.contains(path) || others.containsKey(path)) {
      return super.handle(request);
    }
    final parts = path.split('/').skip(2).toList();
    final name = parts.firstOrNull ?? '';
    const own = {'budgets', 'recurring', 'goals', 'repayment-plans'};
    if (path == '/api/home') {
      final month = request.url.queryParameters['yearMonth'];
      if (month == null || month == home['yearMonth']) {
        return _ok(request, home);
      }
      return _ok(request, months[month] ?? _older(month));
    }
    if (path == '/api/categories') return _ok(request, categories);
    if (path == '/api/accounts') return _ok(request, accounts);
    if (path == '/api/ledgers') return _ok(request, ledgers);
    if (path == '/api/recurring/suggestions') {
      return _ok(request, {'enabled': true, 'suggestions': suggestions});
    }
    if (!own.contains(name)) return super.handle(request);
    requests.add(request);
    final step = '${request.method} $path';
    await holds[step]?.future;
    beforeWrite.remove(step)?.call();
    if (refused.remove(step) case (final status, final body)?) {
      return reply(body, status);
    }
    final result = name == 'budgets'
        ? _budgets(request, parts)
        : _rows(request, name, parts);
    if (step == dropAfter) {
      dropAfter = null;
      down = true;
    }
    if (lost.remove(step)) throw const SocketException('lost');
    return garbled.remove(step) ?? result;
  }

  http.Response _ok(http.Request request, Object body) {
    requests.add(request);
    return reply(body);
  }

  http.Response _budgets(http.Request request, List<String> parts) {
    if (request.method == 'GET') {
      return reply(budgets[request.url.queryParameters['yearMonth']] ?? []);
    }
    if (request.method == 'POST') {
      final body = jsonDecode(request.body) as Json;
      final rows = budgets.putIfAbsent('${body['yearMonth']}', () => []);
      if (rows.any((b) => b['categoryId'] == body['categoryId'])) {
        return reply({'error': '這個分類已經有預算'}, 409);
      }
      rows.add(
        budget(
          'n${++_ids}',
          body['categoryId'] as String?,
          body['amount'] as num,
          0,
        )..['updatedAt'] = ++_clock,
      );
      return reply({'id': rows.last['id']});
    }
    for (final rows in budgets.values) {
      final at = rows.indexWhere((b) => b['id'] == parts[1]);
      if (at < 0) continue;
      if (_stale(request, rows[at])) return _conflict;
      if (request.method == 'DELETE') {
        rows.removeAt(at);
      } else {
        final body = jsonDecode(request.body) as Json;
        rows[at] = {
          ...rows[at],
          'amount': body['amount'],
          'updatedAt': ++_clock,
        };
      }
      return reply({'ok': true});
    }
    return reply({'error': '不存在'}, 404);
  }

  /// 固定收支重送時換成新的內容，其他的只回傳第一次存好的那一筆，和伺服器相同。
  http.Response _create(String name, Json body) {
    final rows = _table(name);
    final ref = knowsRefs ? body['clientRef'] as String? : null;
    if (_refs[ref] case final id?) {
      if (name == 'recurring') {
        rows[rows.indexWhere((row) => row['id'] == id)] = _stored(
          name,
          id,
          body,
        );
      }
      return reply({'id': id, 'inserted': false});
    }
    final id = 'n${++_ids}';
    if (ref != null) _refs[ref] = id;
    rows.add(_stored(name, id, body));
    return reply({'id': id});
  }

  /// 和伺服器一樣補到今天，回傳多了幾筆交易。
  int catchUp() {
    final today = LedgerClock.today();
    var posted = 0;
    for (final row in rules) {
      final item = Recurring.fromJson(row);
      if (!item.isActive || item.needsAttention) continue;
      if (unpostable.contains(item.id)) continue;
      final due = item.dueBetween(DateTime(0), today);
      if (due.isEmpty) continue;
      posted += due.length;
      String day(DateTime at) => at.toIso8601String().substring(0, 10);
      row
        ..['lastGenerated'] = day(due.last)
        ..['nextDate'] = day(
          nextRuns(
            parseDay(item.startDate)!,
            item.frequency,
            last: due.last,
            count: 1,
          ).single,
        )
        ..['updatedAt'] = ++_clock;
    }
    return posted;
  }

  http.Response _rows(http.Request request, String name, List<String> parts) {
    final rows = _table(name);
    if (request.method == 'GET') return reply(rows);
    if (parts.last == 'process') {
      final posted = catchUp();
      return reply({'generated': postsFirst ? 0 : posted});
    }
    if (parts.length == 1 && delayFirst) {
      delayFirst = false;
      _late = () => _create(name, jsonDecode(request.body) as Json);
      return reply({'error': 'timeout'}, 504);
    }
    _late?.call();
    _late = null;
    if (parts.length == 1) {
      return _create(name, jsonDecode(request.body) as Json);
    }
    final at = rows.indexWhere((row) => row['id'] == parts[1]);
    if (at < 0) return reply({'error': '不存在'}, 404);
    if (parts.last == 'toggle') {
      rows[at] = {
        ...rows[at],
        'isActive': rows[at]['isActive'] != true,
        'updatedAt': ++_clock,
      };
      return reply({'isActive': rows[at]['isActive']});
    }
    if (_stale(request, rows[at])) return _conflict;
    if (request.method == 'DELETE') {
      rows.removeAt(at);
    } else {
      rows[at] = {
        ...rows[at],
        ..._stored(name, parts[1], jsonDecode(request.body) as Json),
        if (name == 'recurring') ...{
          'lastGenerated': rows[at]['lastGenerated'],
          'nextDate': rows[at]['nextDate'],
        },
      };
      // 修好以後，伺服器下一次收到請求就會接著補記。
      if (name == 'recurring') catchUp();
    }
    return reply({'ok': true});
  }
}
