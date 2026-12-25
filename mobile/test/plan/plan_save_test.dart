// 存檔的安全：沒收到回應時不說存好、再按一次不會多一筆、不蓋掉別人剛改的、
// 換了帳本仍然存到原本那本。
import 'dart:convert';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/add/plain_error.dart';
import 'package:assetpilot/screens/plan/budget_save.dart';
import 'package:assetpilot/screens/plan/goals_source.dart';
import 'package:assetpilot/screens/plan/plan_models.dart';
import 'package:assetpilot/screens/plan/plan_save.dart';
import 'package:assetpilot/screens/plan/recurring_save.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PlanServer server;

  setUp(() async {
    server = PlanServer()..start();
    await ApiClient.instance.setActiveLedgerId('personal:test');
  });

  int count(String path, String method) => server.to(path, method).length;

  group('新增', () {
    const body = {
      'name': '相機',
      'targetAmount': 30000,
      'targetDate': '2027-06-30',
      'accountId': 'trip',
      'categoryId': null,
    };
    PlanCreate<Goal> create() => PlanCreate(
      list: listGoals,
      idOf: (goal) => goal.id,
      same: (goal, body) => goal.same(body),
      version: (goal) => goal.updatedAt,
    );
    Future<PlanSaved> run(
      PlanCreate<Goal> create, [
      Map<String, dynamic> body = body,
    ]) => create.run(
      body,
      post: () => ApiClient.instance.createGoal({...body, ...create.extra}),
      put: (id) =>
          ApiClient.instance.updateGoal(id, {...body, ...create.extra}),
    );
    final other = {...body, 'targetAmount': 35000};
    Map<String, dynamic> sent(http.Request request) =>
        jsonDecode(request.body) as Map<String, dynamic>;

    test('第一次在重試的那一刻才存好，仍然只有一筆，內容是最後送出的', () async {
      for (final again in [body, other]) {
        final saving = create();
        final before = server.goals.length;
        server.delayFirst = true;
        await expectLater(run(saving), throwsA(isA<PlanUnsure>()));
        expect(await run(saving, again), PlanSaved.saved);
        expect(server.goals, hasLength(before + 1));
        expect(server.goals.last['targetAmount'], again['targetAmount']);
        final posts = server.to('/api/goals', 'POST').map(sent).toList();
        final first = posts[posts.length - 2], second = posts.last;
        expect(first['clientRef'], matches(RegExp(r'^[a-f0-9]{32}$')));
        expect(second['clientRef'], first['clientRef']);
        expect(
          second['clientRefAt'] as int,
          greaterThan(first['clientRefAt'] as int),
        );
      }
    });

    /// 做完這一步就斷線，回應也不見。
    void cut(String step) {
      server.lost.add(step);
      server.dropAfter = step;
    }

    test('修改也沒收到回應，改回原本的內容仍然要送', () async {
      final saving = create();
      cut('POST /api/goals');
      await expectLater(run(saving), throwsA(isA<PlanUnsure>()));
      server.down = false;
      final id = server.goals.last['id'];
      cut('PUT /api/goals/$id');
      await expectLater(run(saving, other), throwsA(isA<PlanUnsure>()));
      server.down = false;
      expect(server.goals.last['targetAmount'], 35000);
      expect(await run(saving), PlanSaved.saved);
      expect(server.goals, hasLength(4));
      expect(server.goals.last['targetAmount'], 30000);
    });

    test('讀完到送出之間換了版本，重讀一次再送', () async {
      final saving = create();
      cut('POST /api/goals');
      await expectLater(run(saving), throwsA(isA<PlanUnsure>()));
      server.down = false;
      final id = server.goals.last['id'];
      server.beforeWrite['PUT /api/goals/$id'] = () =>
          server.goals.last['updatedAt'] = 9999;
      expect(await run(saving, other), PlanSaved.saved);
      expect(server.goals.last['targetAmount'], 35000);
      expect(count('/api/goals/$id', 'PUT'), 2);
    });

    test('舊的伺服器不認得識別碼，先查清單仍然不會多一筆', () async {
      server.knowsRefs = false;
      final saving = create();
      cut('POST /api/goals');
      await expectLater(run(saving), throwsA(isA<PlanUnsure>()));
      server.down = false;
      expect(await run(saving, other), PlanSaved.saved);
      expect(server.goals, hasLength(4));
      expect(server.goals.last['targetAmount'], 35000);
    });

    test('有存進去但沒收到回應，重讀就知道存好了，不會再送', () async {
      server.lost.add('POST /api/goals');
      expect(await run(create()), PlanSaved.saved);
      expect(count('/api/goals', 'POST'), 1);
      expect(server.goals, hasLength(4));
    });

    test('一直連不上就說不確定；再按一次會先找，不會多一筆', () async {
      final saving = create();
      server.lost.add('POST /api/goals');
      // 送出之後就斷線。
      final post = ApiClient.instance.createGoal;
      await expectLater(
        saving.run(
          body,
          post: () async {
            try {
              await post(body);
            } finally {
              server.down = true;
            }
          },
          put: (_) async {},
        ),
        throwsA(isA<PlanUnsure>()),
      );
      // 還沒連上時仍然是不確定，不能說「沒有送出」。
      await expectLater(run(saving), throwsA(isA<PlanUnsure>()));
      server.down = false;
      expect(await run(saving), PlanSaved.saved);
      expect(count('/api/goals', 'POST'), 1);
      expect(server.goals, hasLength(4));
    });

    test('不確定以後改了內容再存，會改那一筆', () async {
      final saving = create();
      server.lost.add('POST /api/goals');
      await expectLater(
        saving.run(
          body,
          post: () async {
            try {
              await ApiClient.instance.createGoal(body);
            } finally {
              server.down = true;
            }
          },
          put: (_) async {},
        ),
        throwsA(isA<PlanUnsure>()),
      );
      server.down = false;
      expect(
        await run(saving, {...body, 'targetAmount': 35000}),
        PlanSaved.saved,
      );
      expect(server.goals, hasLength(4));
      expect(server.goals.last['targetAmount'], 35000);
      expect(count('/api/goals', 'POST'), 1);
    });

    test('本來就有一筆一模一樣的，仍然會新增', () async {
      final first = planGoals().first;
      final twin = {
        for (final key in body.keys) key: first[key],
        'accountId': first['accountId'],
      };
      expect(await run(create(), twin), PlanSaved.saved);
      expect(server.goals, hasLength(4));
    });

    test('伺服器拒絕就是沒有存，說明原因', () async {
      server.refused['POST /api/goals'] = (400, {'error': '日期不對'});
      final saving = create();
      await expectLater(
        run(saving),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 400)),
      );
      expect(server.goals, hasLength(3));
      expect(await run(saving), PlanSaved.saved);
      expect(server.goals, hasLength(4));
    });
  });

  group('修改', () {
    late Goal opened;
    setUp(() => opened = Goal.fromJson(server.goals.first));
    Future<PlanSaved> update(
      Map<String, dynamic> body, {
      Goal? seen,
      void Function(Goal)? onConflict,
    }) => planUpdate(goalTable, seen ?? opened, body, onConflict: onConflict);
    final body = {
      'name': '日本旅行',
      'targetAmount': 70000,
      'targetDate': '2027-05-24',
      'accountId': 'trip',
      'categoryId': null,
    };

    test('別的裝置剛改過時先不存，拿到那邊的內容', () async {
      server.goals.first
        ..['targetAmount'] = 80000
        ..['updatedAt'] = 1500;
      Goal? theirs;
      expect(
        await update(body, onConflict: (goal) => theirs = goal),
        PlanSaved.conflict,
      );
      expect(theirs!.target, 80000);
      expect(count('/api/goals/g1', 'PUT'), 0);
      // 看過以後選這裡的，才會存。
      expect(await update(body, seen: theirs), PlanSaved.saved);
      expect(server.goals.first['targetAmount'], 70000);
    });

    test('讀完到送出之間才被改掉，伺服器拒絕，一樣請使用者選', () async {
      server.beforeWrite['PUT /api/goals/g1'] = () => server.goals.first
        ..['targetAmount'] = 80000
        ..['updatedAt'] = 1500;
      Goal? theirs;
      expect(
        await update(body, onConflict: (goal) => theirs = goal),
        PlanSaved.conflict,
      );
      expect(theirs!.target, 80000);
      expect(server.goals.first['targetAmount'], 80000);
    });

    test('只有版本變了、內容一樣，不必問，用新的版本存', () async {
      server.beforeWrite['PUT /api/goals/g1'] = () =>
          server.goals.first['updatedAt'] = 1500;
      expect(await update(body), PlanSaved.saved);
      expect(count('/api/goals/g1', 'PUT'), 2);
      expect(server.goals.first['targetAmount'], 70000);
    });

    test('已經刪掉的說不在了', () async {
      server.goals.removeAt(0);
      expect(await update(body), PlanSaved.gone);
    });

    test('沒收到回應時重讀；內容沒有變就不說存好', () async {
      server.lost.add('PUT /api/goals/g1');
      expect(await update(body), PlanSaved.saved);
      server.refused['PUT /api/goals/g1'] = (502, {'error': 'bad gateway'});
      final seen = Goal.fromJson(server.goals.first);
      await expectLater(update(body, seen: seen), throwsA(isA<PlanUnsure>()));
    });
  });

  group('刪除', () {
    late Goal opened;
    setUp(() => opened = Goal.fromJson(server.goals.first));
    Future<void> delete() => planDelete(goalTable, opened);

    test('打開以後被改過就不刪；只有版本變了照樣刪', () async {
      server.goals.first
        ..['targetAmount'] = 80000
        ..['updatedAt'] = 1500;
      await expectLater(
        delete(),
        throwsA(
          isA<AddRefusal>().having(
            (e) => e.message,
            'message',
            trKey('uiAppPlanDeleteChanged'),
          ),
        ),
      );
      expect(server.goals, hasLength(3));
      server.goals.first['targetAmount'] = opened.target;
      await delete();
      expect(server.goals, hasLength(2));
    });

    test('沒收到回應但已經不在，或早就刪掉，都算好了', () async {
      server.lost.add('DELETE /api/goals/g1');
      await delete();
      await delete();
      expect(server.goals, hasLength(2));
    });

    test('還在的話不說刪好', () async {
      server.refused['DELETE /api/goals/g1'] = (500, {'error': 'x'});
      await expectLater(delete(), throwsA(isA<PlanUnsure>()));
    });
  });

  group('暫停與恢復', () {
    bool active() =>
        server.rules.firstWhere((r) => r['id'] == 'r2')['isActive'] as bool;

    test('沒收到回應時不重送，才不會又切回去', () async {
      server.lost.add('POST /api/recurring/r2/toggle');
      expect(await setRecurringActive('r2', false), PlanSaved.saved);
      expect(active(), isFalse);
      expect(count('/api/recurring/r2/toggle', 'POST'), 1);
    });

    test('別的裝置已經暫停時，不會變成恢復', () async {
      server.rules.firstWhere((r) => r['id'] == 'r2')['isActive'] = false;
      expect(await setRecurringActive('r2', false), PlanSaved.saved);
      expect(active(), isFalse);
      expect(count('/api/recurring/r2/toggle', 'POST'), 0);
    });
  });

  group('預算', () {
    Json? row(String? category) => server.budgets['2026-12']!
        .where((b) => b['categoryId'] == category)
        .firstOrNull;

    test('一次改、加、刪幾個，沒有變的不送', () async {
      await saveBudgets('2026-12', const [
        BudgetChange('', 45000, 46000),
        BudgetChange('health', null, 800),
        BudgetChange('out', 3000, null),
        BudgetChange('food', 9000, 9000),
      ]);
      expect(row(null)!['amount'], 46000);
      expect(row('health')!['amount'], 800);
      expect(row('out'), isNull);
      expect(count('/api/budgets/b2', 'PUT'), 0);
    });

    test('有存進去但沒收到回應，接著存剩下的', () async {
      server.lost.addAll(['PUT /api/budgets/b0', 'POST /api/budgets']);
      await saveBudgets('2026-12', const [
        BudgetChange('', 45000, 46000),
        BudgetChange('health', null, 800),
        BudgetChange('shop', 4000, 4200),
      ]);
      expect(count('/api/budgets', 'POST'), 1);
      expect(row('shop')!['amount'], 4200);
    });

    test('存到一半失敗，說得出哪些還沒存；再存一次不重複', () async {
      server.refused['POST /api/budgets'] = (400, {'error': '不行'});
      const changes = [
        BudgetChange('', 45000, 46000),
        BudgetChange('health', null, 800),
        BudgetChange('shop', 4000, 4200),
      ];
      late BudgetPartial stopped;
      try {
        await saveBudgets('2026-12', changes);
        fail('應該停下來');
      } on BudgetPartial catch (error) {
        stopped = error;
      }
      expect(stopped.done, 1);
      expect(stopped.left.map((c) => c.categoryId), ['health', 'shop']);
      await saveBudgets('2026-12', changes);
      expect(count('/api/budgets/b0', 'PUT'), 1);
      expect(row('health')!['amount'], 800);
      expect(row('shop')!['amount'], 4200);
    });

    test('別的裝置剛改過的不會被蓋掉', () async {
      row('food')!['amount'] = 9500;
      const changes = [
        BudgetChange('shop', 4000, 4200),
        BudgetChange('food', 9000, 8000),
      ];
      await expectLater(
        saveBudgets('2026-12', changes),
        throwsA(
          isA<BudgetConflict>().having((e) => e.current, 'current', {
            'food': 9500,
          }),
        ),
      );
      expect(row('shop')!['amount'], 4000, reason: '全部都還沒存');
      await saveBudgets('2026-12', const [
        BudgetChange('shop', 4000, 4200),
        BudgetChange('food', 9500, 8000),
      ]);
      expect(row('food')!['amount'], 8000);
    });

    test('讀完到送出之間才被改掉：金額變了要問，只有版本變了就存', () async {
      final food = row('food')!, path = '/api/budgets/${food['id']}';
      const changes = [BudgetChange('food', 9000, 8000)];
      server.beforeWrite['PUT $path'] = () => food
        ..['amount'] = 9500
        ..['updatedAt'] = 1500;
      await expectLater(
        saveBudgets('2026-12', changes),
        throwsA(
          isA<BudgetConflict>().having((e) => e.current, 'current', {
            'food': 9500,
          }),
        ),
      );
      expect(row('food')!['amount'], 9500);
      food['amount'] = 9000;
      server.beforeWrite['PUT $path'] = () => food['updatedAt'] = 1600;
      await saveBudgets('2026-12', changes);
      expect(row('food')!['amount'], 8000);
      server.beforeWrite['DELETE $path'] = () => row('food')!
        ..['amount'] = 7000
        ..['updatedAt'] = 9000;
      await expectLater(
        saveBudgets('2026-12', const [BudgetChange('food', 8000, null)]),
        throwsA(isA<BudgetConflict>()),
      );
      expect(row('food')!['amount'], 7000);
    });
  });

  test('表單打開後換了帳本，仍然存到原本那本', () async {
    final ledger = PlanLedger();
    await ApiClient.instance.setActiveLedgerId('family');
    await ledger.run(
      () => saveBudgets('2026-12', const [BudgetChange('shop', 4000, 4200)]),
    );
    expect(
      server.requests
          .where((r) => r.url.path.startsWith('/api/budgets'))
          .map((r) => r.headers['x-ledger-id'] ?? r.headers['X-Ledger-Id'])
          .toSet(),
      {'personal:test'},
    );
  });

  test('只改手續費時也看得出有沒有存進去', () {
    final item = Recurring.fromJson(
      rule(
        'x',
        'Plus',
        640,
        'course',
        'card',
        '2026-02-09',
        more: {'currency': 'USD', 'fxRate': '32', 'fxFee': 10},
      ),
    );
    final body = {
      'type': 'expense',
      'currency': 'USD',
      'amount': 20,
      'fxRate': 32,
      'fxFee': 10,
      'categoryId': 'course',
      'accountId': 'card',
      'frequency': 'monthly',
      'startDate': '2026-02-09',
      'note': 'Plus',
      'excludeFromStats': false,
    };
    expect(sameRecurring(item, body), isTrue);
    expect(sameRecurring(item, {...body, 'fxFee': 15}), isFalse);
    expect(sameRecurring(item, {...body, 'fxRate': 33}), isFalse);
  });
}
