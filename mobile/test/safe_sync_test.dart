// 草稿重送、換帳本、桌面小工具：不能記錯帳、不能把別本帳的內容寫進來。
import 'dart:async';
import 'dart:io' show Directory, File;

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/app_widget_sync.dart';
import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/offline/offline_draft_core.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/platform/app_link_service.dart';
import 'package:assetpilot/platform/platform_info.dart';
import 'package:assetpilot/screens/accounts/account_saver.dart';
import 'package:assetpilot/screens/plan/budget_source.dart';
import 'package:assetpilot/screens/plan/recurring_source.dart';
import 'package:assetpilot/screens/transactions/ledger_bound.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'accounts/fixture.dart' as fake;
import 'add/add_harness.dart' show setUpAdd;
import 'entry/drafts_fixture.dart';
import 'entry/entry_fixture.dart' show LoginServer;
import 'home/fixture.dart' show FakeHomeServer;
import 'ui/tx_fixture.dart' show reply;

void main() {
  final service = OfflineDraftService.instance;

  group('草稿重送', () {
    setUpAdd();
    setUpDrafts();
    late DraftApi api;

    setUp(() {
      api = OfflineDraftService.overrideApi = _Books();
      OfflineDraftService.overrideSendContext = DraftContext();
    });

    /// 送出去、伺服器已經記好，但沒收到回應。
    Future<OfflineDraft> lose(OfflineDraft draft) async {
      await putDrafts([draft]);
      (api as _Books).loseReply = true;
      final result = await service.submit(draft);
      expect(result.outcome, DraftSubmitOutcome.retryLater);
      (api as _Books).loseReply = false;
      service.pause();
      return (await service.list()).single;
    }

    test('內容沒有改過：不動帳上那一筆，別的裝置改過的內容要留著', () async {
      final draft = await lose(draftOf(1));
      expect((await service.submit(draft)).isSynced, isTrue);
      expect(api.updated, isEmpty);
      expect(await service.list(), isEmpty);
    });

    test('內容改過：帳上那一筆換成現在的內容', () async {
      final draft = await lose(draftOf(1));
      final body = {...draft.payload, 'amount': 150};
      final edited = await service.save(
        payload: body,
        clientRef: draft.clientRef,
      );
      expect((await service.submit(edited)).isSynced, isTrue);
      expect(api.updated, {'row-${refOf(1)}': body});
    });

    test('前後送過兩種內容都沒收到回應，改回第一種也要更新', () async {
      final first = await lose(draftOf(1));
      final second = await service.save(
        payload: {...first.payload, 'amount': 150},
        clientRef: first.clientRef,
      );
      (api as _Books).loseReply = true;
      await service.submit(second);
      (api as _Books).loseReply = false;
      service.pause();
      final back = await service.save(
        payload: first.payload,
        clientRef: first.clientRef,
      );
      expect(back.sentPayload, isEmpty, reason: '不知道帳上是哪一種');
      await service.submit(back);
      expect(api.updated.values.single, first.payload);
    });

    test('轉帳改過：舊的刪掉重記，最後只有一筆', () async {
      final draft = await lose(draftOf(1, kind: OfflineDraftKind.transfer));
      final edited = await service.save(
        payload: {...draft.payload, 'amount': 5000},
        kind: OfflineDraftKind.transfer,
        clientRef: draft.clientRef,
      );
      expect((await service.submit(edited)).isSynced, isTrue);
      final rows = (api as _Books).rows;
      expect(rows.values.map((row) => row['amount']), [5000]);
      expect(api.deleted, hasLength(1));
    });

    test('確定被拒絕時，上次可能記好的內容還記得', () async {
      final draft = await lose(draftOf(1));
      final edited = await service.save(
        payload: {...draft.payload, 'categoryId': 'gone'},
        clientRef: draft.clientRef,
      );
      api.answer = (_) => ApiException(400, '分類不存在');
      expect((await service.submit(edited)).outcome, DraftSubmitOutcome.failed);
      expect((await service.list()).single.sentPayload, draft.payload);
    });

    test('舊版存的草稿讀得回來，送到一半的當成可能已經記好', () async {
      final old = draftOf(1, status: OfflineDraftStatus.sending).toJson();
      expect(old.containsKey('sentPayload'), isFalse);
      await OfflineDraftStore.save('u', '', [OfflineDraft.fromJson(old)!]);
      await OfflineDraftStore.recoverInterruptedSends('u', '');
      final draft = (await OfflineDraftStore.load('u', '')).single;
      expect(draft.status, OfflineDraftStatus.pending);
      expect(draft.sentPayload, draft.payload);
    });

    test('確認權限的時候換人登入，不能用新的人送出', () async {
      final asking = _SlowContext();
      OfflineDraftService.overrideSendContext = asking;
      await putDrafts([draftOf(1)]);
      final sending = service.submit(draftOf(1));
      await asking.asked.future;
      await http.runWithClient(
        () => ApiClient.instance.exchangeAppAuthTicket('other'),
        () => MockClient(
          (_) async => http.Response(
            '{}',
            200,
            headers: {'set-cookie': 'authToken=other; Path=/'},
          ),
        ),
      );
      asking.answer.complete(false);
      expect((await sending).isSynced, isFalse);
      expect(api.created, isEmpty);
      await ApiClient.instance.logout();
    });
  });

  group('換帳本', () {
    testWidgets('送出和補傳照片都留在草稿自己的帳本，通知後的重讀用現在的帳本', (tester) async {
      final server = fake.AccountServer();
      await server.install();
      final api = ApiClient.instance;
      await api.setActiveLedgerId('shared:a');
      final read = <String>[];
      void reread() => read.add(api.requestLedgerId);
      ledgerRevision.addListener(reread);
      addTearDown(() => ledgerRevision.removeListener(reread));
      await tester.pump(const Duration(seconds: 1));
      read.clear();
      await api.inLedger('shared:a', () async {
        await api.setActiveLedgerId('shared:b');
        expect(api.requestLedgerId, 'shared:a');
        ledgerChanges.value++;
      });
      await tester.pump(const Duration(seconds: 1));
      expect(read, ['shared:b']);
    });

    testWidgets('帶著條件打開的清單，在別頁換帳本也會丟掉條件', (tester) async {
      await fake.AccountServer().install();
      await tester.pumpWidget(
        MaterialApp(
          home: LedgerBound(
            builder: (_, switched) => Text(switched ? '全部' : '只看一個帳戶'),
          ),
        ),
      );
      expect(find.text('只看一個帳戶'), findsOneWidget);
      await ApiClient.instance.setActiveLedgerId('shared:1');
      await tester.pump();
      expect(find.text('全部'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('預算頁讀到一半換帳本：不能把上一本的時區記到新的帳本', (tester) async {
      final server = FakeHomeServer()..install();
      for (final path in ['/api/categories', '/api/recurring']) {
        server.others[path] = (_) => <Object>[];
      }
      LedgerClock.reset();
      LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 24, 17);
      addTearDown(() {
        LedgerClock.overrideUtcNow = null;
        LedgerClock.reset();
      });
      final normal = ApiClient.testClientFactory!;
      final gate = Completer<void>();
      ApiClient.testClientFactory = () => MockClient((request) async {
        await gate.future;
        if (request.url.path == '/api/home') {
          return reply({...server.home, 'today': '2026-12-25', 'hour': 1.0});
        }
        return http.Response.fromStream(
          await normal().send(
            http.Request(request.method, request.url)
              ..headers.addAll(request.headers),
          ),
        );
      });
      final source = BudgetSource()..start();
      await tester.pump();
      ApiClient.testClientFactory = normal;
      await ApiClient.instance.setActiveLedgerId('shared:ny');
      source.dispose();
      await LedgerClock.learn({'today': '2026-12-24', 'hour': 12.0});
      gate.complete();
      await tester.pump(const Duration(seconds: 1));
      expect(LedgerClock.today(), DateTime(2026, 12, 24));
      await ApiClient.instance.setActiveLedgerId('');
    });
  });

  group('新增帳戶', () {
    testWidgets('新的伺服器認得識別碼：回第一次的那一個，再改成現在的內容', (tester) async {
      final server = fake.AccountServer();
      await server.install();
      final saver = AccountSaver(<T>(action) => action());
      final refs = <Object?>{};
      server.override = (r) {
        if (r.method != 'POST') return null;
        refs.add(fake.bodyOf(r)['clientRef']);
        return reply({'error': 'timeout'}, 504);
      };
      Map<String, Object> body(String name) => {
        'name': name,
        'category': 'bank',
        'currency': 'TWD',
        'initialBalance': 0,
      };
      expect(await saver.create(body('旅遊基金')), isA<AccountRefused>());
      // 查清單的時候還沒有，按下存好時才做完。
      server.override = (r) {
        if (r.method != 'POST') return null;
        refs.add(fake.bodyOf(r)['clientRef']);
        server.override = null;
        server.accounts = [
          ...server.accounts,
          fake.account('made', '旅遊基金', 'bank', 0),
        ];
        return reply({'id': 'made', 'inserted': false});
      };
      expect(await saver.create(body('日本旅遊')), isA<AccountSaved>());
      expect(refs, hasLength(1), reason: '重送要用同一個識別碼');
      expect(server.byId('made')['name'], '日本旅遊');
    });
  });

  group('取消登入', () {
    testWidgets('取消後才拿到的登入要請伺服器登出，後來另外登入的那個留著', (tester) async {
      LoginServer().install(tester);
      final api = ApiClient.instance;
      final loggedOut = <String?>[];
      final cancelled = [false];
      http.Response session(String token) => http.Response(
        '{}',
        200,
        headers: {'set-cookie': 'authToken=$token; Path=/'},
      );
      http.Client client(String token, [Future<void>? wait]) =>
          MockClient((request) async {
            if (request.url.path == '/api/auth/logout') {
              loggedOut.add(request.headers['Cookie']);
              return reply({'ok': true});
            }
            await wait;
            return session(token);
          });
      await tester.runAsync(() async {
        // 在真正的時間裡建立，不然完成了也不會往下走。
        final gate = Completer<void>();
        final first = http.runWithClient(
          () => api.exchangeAppAuthTicket('a', abandoned: () => cancelled[0]),
          () => client('first', gate.future),
        );
        final outcome = expectLater(first, throwsA(isA<SignInCancelled>()));
        cancelled[0] = true;
        await http.runWithClient(
          () => api.exchangeAppAuthTicket('b'),
          () => client('second'),
        );
        gate.complete();
        await outcome;
        expect(loggedOut, ['authToken=first']);
        expect(api.isLoggedIn, isTrue);
        expect(api.mediaHeaders()['Cookie'], 'authToken=second');
        await api.logout();
      });
    });
  });

  group('照片', () {
    test('伺服器出錯時可能已經存好，要重讀；確定不收的不用', () async {
      final photo = await _photo();
      final before = ledgerChanges.value;
      for (final (status, changes) in [(504, 1), (408, 2), (413, 2)]) {
        await expectLater(
          http.runWithClient(
            () => ApiClient.instance.uploadTransactionPhotos('t', [photo]),
            () => MockClient((_) async => reply({'error': 'x'}, status)),
          ),
          throwsA(isA<ApiException>()),
        );
        expect(ledgerChanges.value, before + changes, reason: '$status');
      }
    });
  });

  group('Android 小工具', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final sent = <String, Map<Object?, Object?>>{};
    setUp(() {
      sent.clear();
      PlatformInfo.override = AppPlatform.android;
      LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 24, 4);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('assetpilot/widgets'), (
            call,
          ) async {
            sent[call.method] = call.arguments as Map? ?? {};
            return null;
          });
    });
    tearDown(() {
      PlatformInfo.override = null;
      LedgerClock.overrideUtcNow = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('assetpilot/widgets'),
            null,
          );
    });

    Future<void> remind({
      List<Recurring> recurring = const [],
      List<Account> accounts = const [],
    }) => AppWidgetSync.updateRecurringReminders(
      recurring: recurring,
      categoryNames: const {},
      accountNames: const {},
      accounts: accounts,
    );

    Recurring item(num amount, String currency, String rate) =>
        Recurring.fromJson({
          'id': 'r',
          'type': 'expense',
          'amount': amount,
          'currency': currency,
          'fxRate': rate,
          'frequency': 'monthly',
          'startDate': '2026-12-26',
          'note': '雲端硬碟',
          'isActive': true,
        });

    test('外幣固定支出寫原本的外幣金額', () async {
      await remind(recurring: [item(320, 'USD', '32')]);
      expect(
        sent['updateRecurringReminders']!['reminderAmount0'],
        '-USD 10.00',
      );
      await remind(recurring: [item(390, 'TWD', '1')]);
      expect(
        sent['updateRecurringReminders']!['reminderAmount0'],
        contains('390'),
      );
    });

    test('下次結帳日寫成結帳，不是截止', () async {
      await remind(
        accounts: [
          Account.fromJson(
            fake.account('card', '現金回饋卡', 'credit_card', -12450, {
              ...fake.closing5,
              'lastCyclePayment': 0,
              'cycleEnd': '2026-12-24',
            }),
          ),
        ],
      );
      final args = sent['updateRecurringReminders']!;
      expect(args['reminderDate0'], '今天結帳');
      expect(args['reminderStatus0'], 1, reason: '不是逾期');
    });

    for (final (ledger, personal) in [('shared:1', false), ('', true)]) {
      testWidgets(personal ? '個人帳本會更新小工具' : '看共用帳本時不蓋掉個人帳本的小工具', (
        tester,
      ) async {
        final server = FakeHomeServer()..install();
        for (final path in [
          '/api/categories',
          '/api/recurring',
          '/api/accounts',
        ]) {
          server.others[path] = (_) => <Object>[];
        }
        await ApiClient.instance.setActiveLedgerId(ledger);
        addTearDown(() => ApiClient.instance.setActiveLedgerId(''));
        sent.clear();
        final budget = BudgetSource()..start();
        final recurring = RecurringSource()..start();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(budget.data, isNotNull);
        expect(recurring.data, isNotNull);
        expect(sent.keys.toSet().difference({'clearDashboard'}), {
          if (personal) ...['updateBudgetAlerts', 'updateRecurringReminders'],
        });
        budget.dispose();
        recurring.dispose();
      });
    }
  });
}

/// 同一個識別碼只記一次的帳本，規則照 server/internal/transactions。
class _Books extends DraftApi {
  final rows = <String, Map<String, dynamic>>{};

  /// 記好了，但 App 沒有收到回應。
  bool loseReply = false;

  @override
  Future<Map<String, dynamic>> createTransaction(
    Map<String, dynamic> body,
  ) async {
    final error = answer?.call(body);
    if (error != null) throw error;
    created.add(body);
    final id = 'row-${body['clientRef']}';
    final inserted = !rows.containsKey(id);
    if (inserted) rows[id] = body;
    if (loseReply) throw ApiException(504, 'timeout');
    return {'id': id, 'inserted': inserted};
  }

  @override
  Future<void> deleteTransaction(String id) async {
    await super.deleteTransaction(id);
    rows.remove(id);
  }
}

class _SlowContext extends DraftContext {
  final asked = Completer<void>();
  final answer = Completer<bool>();

  @override
  Future<bool> refreshLedgerReadOnly() {
    asked.complete();
    return answer.future;
  }
}

Future<String> _photo() async {
  final file = File('${Directory.systemTemp.path}/assetpilot-safe-sync.jpg');
  await file.writeAsBytes([0xff, 0xd8, 0xff, 0xd9]);
  addTearDown(file.delete);
  return file.path;
}
