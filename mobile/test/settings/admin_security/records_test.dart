// 登入紀錄與操作紀錄：篩選、選取、刪除、匯出、換頁、保留時間與清除。
import 'dart:async';
import 'dart:convert';

import 'package:assetpilot/screens/admin/audit_section.dart';
import 'package:assetpilot/screens/admin/logins_section.dart';
import 'package:assetpilot/screens/admin/records.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'security_fixture.dart';

const _logs = '/api/admin/login-audit';
const _audit = '/api/admin/data-audit';

void main() {
  late SecurityServer server;
  setUp(() async {
    server = SecurityServer()
      ..logins = [
        for (var i = 0; i < 70; i++)
          adminLogin(i, ok: i % 7 != 3, reason: 'turnstile_failed'),
      ]
      ..audit = [
        for (var i = 0; i < 120; i++)
          auditLog(
            i,
            i.isEven ? 'admin.system_settings.update' : 'api_token_create',
            result: i % 10 == 9 ? 'failed' : 'success',
          ),
      ];
    await server.install();
  });

  Future<void> logins(WidgetTester tester, {bool canWrite = true}) =>
      openPage(tester, LoginsSection(canWrite: canWrite));
  Future<void> audits(WidgetTester tester, {bool canWrite = true}) =>
      openPage(tester, AuditSection(canWrite: canWrite));
  Finder row(int i) => find.byKey(ValueKey('login-la_$i'));

  /// 真的會讀寫檔案，按鈕不再轉才算做完，電腦忙的時候會比較久。
  Future<void> export(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump();
    final working = find.byWidgetPredicate((w) => w is ApButton && w.busy);
    for (var i = 0; i < 500 && working.evaluate().isNotEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(working, findsNothing);
    await settle(tester);
  }

  group('登入紀錄', () {
    testWidgets('篩選看得到筆數，清除條件就回來', (tester) async {
      await logins(tester);
      expect(find.text('70 筆'), findsOneWidget);
      expect(find.text('看到 50 筆，共 70 筆'), findsOneWidget);
      await press(tester, '篩選');
      await press(tester, '全部結果');
      await press(tester, '只看失敗');
      // 按「看結果」以前還沒有生效。
      expect(find.text('70 筆'), findsOneWidget);
      await press(tester, '看結果');
      expect(find.text('10 筆'), findsOneWidget);
      expect(find.text('篩選（1）'), findsOneWidget);
      expect(has('沒有通過真人驗證'), findsNWidgets(10));
      await press(tester, '清除條件');
      expect(find.text('70 筆'), findsOneWidget);
    });

    testWidgets('選取刪除：確認寫的筆數和送出的一樣，條件一變就清掉', (tester) async {
      await logins(tester);
      await press(tester, '選取');
      await press(tester, row(0));
      await press(tester, row(3));
      expect(find.text('已選 2 筆'), findsOneWidget);
      await press(tester, '篩選');
      await press(tester, '全部結果');
      await press(tester, '只看失敗');
      await press(tester, '看結果');
      expect(has('已選'), findsNothing);
      await press(tester, '清除條件');

      await tester.longPress(row(1));
      await settle(tester);
      await press(tester, row(2));
      await press(tester, '刪除');
      expect(find.text('刪除 2 筆登入紀錄？'), findsOneWidget);
      expect(has('不會把人登出'), findsOneWidget);
      expect(server.writes, isEmpty);
      await press(tester, '刪除 2 筆');
      expect(server.sent('POST $_logs/batch-delete').single, {
        'ids': ['la_1', 'la_2'],
        'confirm': 'DELETE_LOGIN_AUDIT_LOGS',
      });
      expect(find.text('已刪除 2 筆登入紀錄'), findsOneWidget);
      expect(find.text('68 筆'), findsOneWidget);
      expect(has('已選'), findsNothing);
    });

    testWidgets('選取看得到的不會選到還沒看到的，返回先離開選取', (tester) async {
      await logins(tester);
      await press(tester, '選取');
      await press(tester, '選取看得到的 50 筆');
      expect(find.text('已選 50 筆'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(has('已選'), findsNothing);
      expect(find.text('登入紀錄'), findsOneWidget);
    });

    testWidgets('重讀後已經不在的不算在選取裡', (tester) async {
      await logins(tester);
      await tester.longPress(row(1));
      await settle(tester);
      await press(tester, row(2));
      server.logins = server.logins.where((l) => l['id'] != 'la_2').toList();
      await tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
      await settle(tester);
      expect(find.text('已選 1 筆'), findsOneWidget);
      await press(tester, '刪除');
      await press(tester, '刪除 1 筆');
      expect(server.writes.single.url.path, '$_logs/la_1');
      expect(server.writes.single.method, 'DELETE');
    });

    testWidgets('刪除沒收到回應：說不確定，再按一次說已刪除而不是找不到', (tester) async {
      server.lost.add('DELETE $_logs/la_0');
      await logins(tester);
      await press(tester, row(0));
      expect(find.text('刪除這筆紀錄'), findsOneWidget);
      await press(tester, '刪除這筆紀錄');
      await press(tester, '刪除 1 筆');
      expect(has('不確定有沒有做完'), findsOneWidget);
      expect(has('已刪除'), findsNothing);
      await press(tester, '刪除 1 筆');
      expect(find.text('已刪除 1 筆登入紀錄'), findsOneWidget);
    });

    testWidgets('真的不在了：照伺服器說的，不說刪好了', (tester) async {
      await logins(tester);
      server.logins = server.logins.skip(1).toList();
      await press(tester, row(0));
      await press(tester, '刪除這筆紀錄');
      await press(tester, '刪除 1 筆');
      expect(find.text('登入紀錄不存在'), findsOneWidget);
    });

    testWidgets('舊紀錄不能刪，選取時按下去是看內容', (tester) async {
      server.logins = [
        {...adminLogin(0), 'id': 'ts:123'},
        adminLogin(1),
      ];
      await logins(tester);
      await press(tester, '選取');
      await press(tester, find.byKey(const ValueKey('login-ts:123')));
      expect(find.text('瀏覽器資訊'), findsOneWidget);
      expect(find.text('刪除這筆紀錄'), findsNothing);
      expect(find.text('已選 0 筆'), findsOneWidget);
    });

    testWidgets('匯出篩選後的全部，不是只有看得到的；取消時不說已下載', (tester) async {
      await logins(tester);
      server.files.saves = false;
      await export(tester, '匯出 CSV');
      expect(find.text('已下載登入紀錄'), findsNothing);
      server.files.saves = true;
      await export(tester, '匯出 CSV');
      expect(find.text('已下載登入紀錄'), findsOneWidget);
      final (:name, :mime, :bytes) = server.files.saved.single;
      expect(name, matches(r'^login-audit-\d+\.csv$'));
      expect(mime, 'text/csv');
      final lines = utf8.decode(bytes).split('\n');
      expect(lines, hasLength(71));
      expect(lines[0], contains('loginAt,ipAddress'));
      expect(lines[1], startsWith('"2026/12/24 19:20:00","203.0.113.3","TW"'));
    });

    testWidgets('我自己：沒有篩選、匯出、選取與刪除', (tester) async {
      await logins(tester);
      await press(tester, '選取');
      await press(tester, '我自己');
      for (final gone in ['篩選', '匯出 CSV', '選取', '已選 0 筆']) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
      expect(server.requests.last.url.queryParameters['scope'], 'admin-self');
      await press(tester, row(0));
      expect(find.text('刪除這筆紀錄'), findsNothing);
      expect(find.text('結果'), findsNothing);
    });

    testWidgets('只能看的管理員沒有會被拒絕的按鈕', (tester) async {
      await logins(tester, canWrite: false);
      expect(find.text('篩選'), findsOneWidget);
      expect(find.text('匯出 CSV'), findsNothing);
      expect(find.text('選取'), findsNothing);
      await tester.longPress(row(0));
      await settle(tester);
      expect(has('已選'), findsNothing);
    });

    testWidgets('五百筆只建立看得到的列', (tester) async {
      server.logins = [for (var i = 0; i < 500; i++) adminLogin(i)];
      await openPage(
        tester,
        const LoginsSection(canWrite: true),
        size: const Size(390, 844),
      );
      expect(tester.widgetList(find.byType(RecordRow)).length, lessThan(25));
    });

    testWidgets('200 但格式不對，不能說沒有紀錄', (tester) async {
      server.refused['GET $_logs'] = (200, {'ok': true});
      await logins(tester);
      expect(has('沒有符合的登入紀錄'), findsNothing);
      expect(find.text('再試一次'), findsOneWidget);
    });
  });

  group('操作紀錄', () {
    testWidgets('換頁、內容換成白話', (tester) async {
      await audits(tester);
      expect(find.text('120 筆'), findsOneWidget);
      expect(find.text('第 1 頁，共 3 頁'), findsOneWidget);
      expect(find.text('改系統設定'), findsNWidgets(25));
      expect(find.text('demo@example.com'), findsWidgets);
      await press(tester, find.byTooltip('比較舊的'));
      expect(find.text('第 2 頁，共 3 頁'), findsOneWidget);
      expect(server.reads(_audit).last.url.query, 'page=2&pageSize=50');
    });

    testWidgets('以前只看得到代號的操作與結果，都寫成白話', (tester) async {
      server.audit = [
        auditLog(0, 'ledger.delete', metadata: {'ledger_name': '旅行'}),
        auditLog(1, 'mcp_connection_update'),
        auditLog(2, 'keyring.rotation.paused', result: 'failure', user: ''),
        auditLog(3, 'export_transactions', result: 'cancelled'),
      ];
      await audits(tester);
      expect(find.text('改 AI 工具連線'), findsOneWidget);
      expect(has('失敗・系統'), findsOneWidget);
      expect(has('已取消・'), findsOneWidget);
      expect(
        tester
            .widgetList<RecordRow>(find.byType(RecordRow))
            .map((row) => row.alert.isNotEmpty && row.danger),
        [false, false, true, false],
      );
      await press(tester, '刪除共用帳本');
      expect(find.text('旅行'), findsOneWidget);
      expect(find.text('帳本'), findsOneWidget);
    });

    testWidgets('明細列出每一個細節欄位', (tester) async {
      server.audit = [
        auditLog(
          0,
          'admin.user.role_change',
          user: 'u9',
          metadata: {
            'target_email': 'mei@example.com',
            'old_role': 'user',
            'newRole': 'readonly',
            'self': false,
            'empty': '',
          },
        ),
        auditLog(1, 'something.new', user: ''),
        // 自動輪替金鑰的紀錄，伺服器寫的使用者是 system。
        auditLog(2, 'keyring.rotation.completed', user: 'system'),
      ];
      await audits(tester);
      expect(find.text('something.new'), findsOneWidget);
      expect(find.text('系統'), findsNWidgets(2));
      await press(tester, '改使用者角色');
      expect(has('已經刪除的使用者・超級管理員'), findsOneWidget);
      expect(find.text('mei@example.com'), findsOneWidget);
      expect(find.text('一般使用者'), findsOneWidget);
      expect(find.text('Mozilla/5.0 (Macintosh)'), findsOneWidget);
      expect(find.text('empty'), findsNothing);
    });

    testWidgets('篩選送給伺服器，回到第一頁；匯出用同樣的條件', (tester) async {
      await audits(tester);
      await press(tester, find.byTooltip('比較舊的'));
      await press(tester, '篩選');
      await press(tester, '全部動作');
      await press(tester, '金鑰與憑證');
      await press(tester, '看結果');
      final sent = server.reads(_audit).last.url.queryParameters;
      expect(sent['page'], '1');
      expect(sent['action'], contains('api_token_create'));
      expect(find.text('60 筆'), findsOneWidget);
      await export(tester, '匯出符合的 60 筆');
      expect(find.text('已下載操作紀錄'), findsOneWidget);
      final path = server.reads('$_audit/export').single.url;
      expect(path.queryParameters, {'action': sent['action']});
      expect(server.files.saved.single.name, 'audit-log-1.csv');
    });

    testWidgets('匯出收到網頁時不存，也不說不確定', (tester) async {
      server.exportMime = 'text/html';
      await audits(tester);
      await export(tester, '匯出全部 120 筆');
      expect(has('檔案沒有下載完'), findsOneWidget);
      expect(server.files.saved, isEmpty);
    });

    testWidgets('先送後到的舊條件不能蓋掉新的', (tester) async {
      final slow = Completer<void>();
      await audits(tester);
      server.waits['result=failed'] = slow.future;
      Future<void> only(String now, String next) async {
        await press(tester, has('篩選'));
        await press(tester, now);
        await press(tester, next);
        await press(tester, '看結果');
      }

      await only('全部結果', '失敗');
      // 讀到以前，舊的內容不能當成新條件的結果，也不能拿去匯出。
      expect(find.text('120 筆'), findsNothing);
      expect(enabled(tester, '匯出符合的 120 筆'), isFalse);
      await only('失敗', '成功');
      expect(find.text('108 筆'), findsOneWidget);
      slow.complete();
      await settle(tester);
      expect(find.text('108 筆'), findsOneWidget);
    });

    testWidgets('換了條件卻讀不到：不留著不符合的內容', (tester) async {
      await audits(tester);
      server.refused['GET $_audit'] = (500, {'error': '內部錯誤'});
      await press(tester, '篩選');
      await press(tester, '全部動作');
      await press(tester, '刪除紀錄');
      await press(tester, '看結果');
      expect(find.text('改系統設定'), findsNothing);
      expect(find.text('再試一次'), findsOneWidget);
    });

    testWidgets('使用者名單讀不到時，不說他已經刪除', (tester) async {
      server.refused['GET /api/admin/users'] = (500, {'error': '內部錯誤'});
      await audits(tester);
      expect(find.text('已經刪除的使用者'), findsNothing);
      expect(find.text('u1'), findsWidgets);
    });

    testWidgets('保留時間：存好才能清除，清除前說清楚', (tester) async {
      await audits(tester);
      await press(tester, find.byTooltip('比較舊的'));
      await press(tester, find.byTooltip('比較舊的'));
      await press(tester, '90 天');
      await press(tester, '30 天');
      expect(find.text('先把保留時間存好，才能清除。'), findsOneWidget);
      await press(tester, '清除過期的紀錄');
      expect(find.text('清除過期的操作紀錄？'), findsNothing);
      await press(tester, '存好修改');
      expect(server.sent('PUT $_audit/retention').single, {
        'retention_days': '30',
      });
      await press(tester, '清除過期的紀錄');
      expect(find.text('刪掉超過 30 天的操作紀錄。'), findsOneWidget);
      expect(server.sent('POST $_audit/purge'), isEmpty);
      await press(tester, '清除過期的紀錄');
      expect(server.sent('POST $_audit/purge').single, {
        'confirm': 'PURGE_EXPIRED_AUDIT_LOGS',
      });
      expect(find.text('已刪除 65 筆 2026/09/25 20:00:00 以前的紀錄。'), findsOneWidget);
      // 原本在第 3 頁，清完只剩 2 頁。
      expect(find.text('第 2 頁，共 2 頁'), findsOneWidget);
    });

    testWidgets('清除前別人改了保留時間：不能照新的時間刪，要重新看過', (tester) async {
      server.retention = '365';
      await audits(tester);
      await press(tester, '清除過期的紀錄');
      expect(find.text('刪掉超過 365 天的操作紀錄。'), findsOneWidget);
      server.retention = '30';
      await press(tester, '清除過期的紀錄');
      expect(server.sent('POST $_audit/purge'), isEmpty);
      expect(has('保留時間剛剛改成「30 天」'), findsOneWidget);
      await press(tester, '先不要');
      await press(tester, '清除過期的紀錄');
      expect(find.text('刪掉超過 30 天的操作紀錄。'), findsOneWidget);
      await press(tester, '清除過期的紀錄');
      expect(server.sent('POST $_audit/purge'), hasLength(1));
    });

    testWidgets('清除前連不上：確定沒有刪，不說不確定', (tester) async {
      await audits(tester);
      await press(tester, '清除過期的紀錄');
      server.down = true;
      await press(tester, '清除過期的紀錄');
      // 讀取會自己再試一次。
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
      expect(find.text('現在沒有網路，什麼都沒有改。連上後再試一次。'), findsOneWidget);
      expect(has('不確定'), findsNothing);
      expect(server.sent('POST $_audit/purge'), isEmpty);
    });

    testWidgets('一直保留就沒有清除；還沒存就離開會先問', (tester) async {
      server.retention = 'forever';
      await audits(tester);
      expect(has('沒有過期的紀錄可以清除'), findsOneWidget);
      expect(find.text('清除過期的紀錄'), findsOneWidget);
      await press(tester, '一直保留');
      await press(tester, '365 天');
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('繼續編輯'), findsOneWidget);
    });

    testWidgets('只能看的管理員：看得到保留時間，沒有匯出與清除', (tester) async {
      await audits(tester, canWrite: false);
      expect(find.text('90 天'), findsOneWidget);
      expect(has('匯出'), findsNWidgets(1)); // 只有頁面說明那一句
      expect(has('清除'), findsNothing);
      expect(find.text('存好修改'), findsNothing);
    });
  });
}
