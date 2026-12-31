import 'dart:convert';
import 'dart:io' show SocketException;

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

  /// 這個月份的預算存不進去。
  String? brokenMonth;

  /// 除了現金以外的帳戶，或 [cash] 不在時的全部帳戶。
  List<Json> otherAccounts = const [];
  bool hasCash = true;

  /// 下一次改帳戶以前，別的地方剛好又記了 200 元。
  bool race = false;

  /// 收到了、做完了，但回應在路上不見。
  final lost = <String>{};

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
        final month = body()['yearMonth'] as String;
        if (month == brokenMonth) return reply({'error': 'busy'}, 503);
        budgets[month] = body()['amount'] as num;
        if (month == '2026-12') _finish(StartStep.budget);
        return reply({'id': 'b', 'ok': true}, 201);
      case ('GET', '/api/accounts'):
        requests.add(request);
        return reply([if (hasCash) cash, ...otherAccounts]);
      case ('PUT', '/api/accounts/cash'):
        requests.add(request);
        if (race) {
          race = false;
          cash = {...cash, 'balance': -320, 'updatedAt': 8};
        }
        // 沒有說是哪一版的照樣收下，和真的伺服器相同。
        if (body()['expectedUpdatedAt'] case final seen?
            when seen != cash['updatedAt']) {
          return reply({'error': 'Conflict'}, 409);
        }
        final num opening = body()['initialBalance'] as num;
        cash = {
          ...cash,
          'balance': cash['balance'] + opening - cash['initialBalance'],
          'initialBalance': opening,
          'updatedAt': cash['updatedAt'] + 1,
        };
        if (opening != 0) _finish(StartStep.balance);
        if (lost.contains(path)) throw const SocketException('lost');
        return reply({'ok': true});
      case ('PUT', '/api/user/settings/start'):
        requests.add(request);
        if (putAway != 200) return reply({'error': 'busy'}, putAway);
        if (body()['name'] == balanceFilled) {
          _finish(StartStep.balance);
        } else {
          _start ??= home['start'];
          home['start'] = body()['putAway'] == true ? null : _start;
        }
        return reply({'putAway': <Object>[]});
    }
    return super.handle(request);
  }

  Object? _start;

  void _finish(StartStep step) {
    done.add(step);
    home = startedHome(done);
  }
}
