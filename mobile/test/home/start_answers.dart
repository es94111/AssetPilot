import 'dart:convert';

import 'package:assetpilot/screens/home/home_start.dart';
import 'package:http/http.dart' as http;

import 'fixture.dart';

/// 新帳號的首頁：什麼都還沒有。
Json emptyHome() => demo('home')
  ..addAll({
    'started': false,
    'income': 0,
    'expense': 0,
    'net': 0,
    'expenseAfterToday': 0,
    'budget': null,
    'previous': {'through': '2026-11-24', 'income': 0, 'expense': 0},
    'daily': List.filled(24, 0),
    'previousDaily': List.filled(30, 0),
    'categories': <Object>[],
    'incomeCategories': <Object>[],
    'recent': <Object>[],
    'upcoming': {'days': 7, 'expense': 0, 'income': 0, 'items': <Object>[]},
    'netWorth': _worth(0),
    'todo': {
      'invoices': 0,
      'uncategorized': 0,
      'recurring': 0,
      'shortfall': null,
    },
    'start': {'card': 'start'},
  });

Json _worth(num total) => {
  'total': total,
  'cash': total,
  'stocks': 0,
  'debt': 0,
  'unpricedStocks': 0,
  'missingRates': <Object>[],
};

/// 記了一筆 120 元，做完 [done] 那幾件。
Json startedHome([Set<StartStep> done = const {}]) => emptyHome()
  ..addAll({
    'started': true,
    'expense': 120,
    'net': -120,
    'daily': [...List.filled(23, 0), 120],
    'recent': [
      {
        ...(demo('home')['recent'] as List).first as Json,
        'amount': 120,
        'note': '排骨便當',
      },
    ],
    'budget': done.contains(StartStep.budget)
        ? {'total': 20000, 'fixedLeft': 0, 'left': 19880, 'perDay': 2480}
        : null,
    'netWorth': _worth(done.contains(StartStep.balance) ? 5000 : -120),
    'start': {
      'card': done.length == 3 ? 'done' : 'list',
      'name': 'list',
      'steps': {
        for (final step in StartStep.values) step.name: done.contains(step),
      },
    },
  });

/// 上次記到 8 月 20 日。
Json backHome() => emptyHome()
  ..addAll({
    'started': true,
    'netWorth': _worth(5000),
    'start': {
      'card': 'back',
      'name': 'back:personal:2026-08-20',
      'lastDate': '2026-08-20',
    },
  });

/// 會記得填了什麼的假伺服器，填好以後首頁跟著變。
class FakeStartServer extends FakeHomeServer {
  FakeStartServer({super.home});

  /// 做完的事，以及現金帳戶。
  final done = <StartStep>{};
  Json cash = {
    'id': 'cash',
    'name': '現金',
    'category': 'cash',
    'currency': 'TWD',
    'balance': -120,
    'initialBalance': 0,
    'isActive': true,
    'updatedAt': 7,
  };

  /// 每個月的總預算。
  final budgets = <String, num>{};

  /// 下一次改帳戶時，先說別的地方剛改過。
  bool race = false;

  /// 收起引導卡時回的狀態。
  int putAway = 200;

  @override
  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path, method = request.method;
    Json body() => jsonDecode(request.body) as Json;
    if (down || broken.contains(path)) return super.handle(request);
    switch ((method, path)) {
      case ('GET', '/api/budgets'):
        requests.add(request);
        final month = request.url.queryParameters['yearMonth']!;
        return reply([
          if (budgets[month] case final amount?)
            {
              'id': month,
              'categoryId': null,
              'yearMonth': month,
              'amount': amount,
              'used': 120,
              'updatedAt': 1,
            },
        ]);
      case ('POST', '/api/budgets'):
        requests.add(request);
        budgets[body()['yearMonth'] as String] = body()['amount'] as num;
        _finish(StartStep.budget);
        return reply({'id': 'b', 'ok': true}, 201);
      case ('GET', '/api/accounts'):
        requests.add(request);
        return reply([cash]);
      case ('PUT', '/api/accounts/cash'):
        requests.add(request);
        if (race) {
          race = false;
          cash = {...cash, 'balance': -320, 'updatedAt': 8};
          return reply({'error': 'Conflict'}, 409);
        }
        cash = {...cash, 'initialBalance': body()['initialBalance']};
        _finish(StartStep.balance);
        return reply({'ok': true});
      case ('PUT', '/api/user/settings/start'):
        requests.add(request);
        if (putAway != 200) return reply({'error': 'busy'}, putAway);
        home['start'] = body()['putAway'] == true ? null : home['start'];
        return reply({'putAway': <Object>[]});
    }
    return super.handle(request);
  }

  void _finish(StartStep step) {
    done.add(step);
    home = startedHome(done);
  }
}
