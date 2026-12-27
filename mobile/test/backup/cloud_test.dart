// Restic 與 MEGA S4：條件、立即備份、金鑰不顯示也不留下。
import 'dart:io';

import 'package:assetpilot/screens/admin/backup_section.dart';
import 'package:assetpilot/screens/admin/photos_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../settings/steps.dart' hide Json, SettingsServer, ago;
import 'backup_fixture.dart';

Future<http.Response> _lost(http.Request _) async =>
    throw const SocketException('lost');

void main() {
  late BackupServer server;
  setUp(() async {
    server = BackupServer();
    await server.install();
  });

  Future<void> open(WidgetTester tester, {bool canWrite = true}) =>
      openPage(tester, BackupSection(canWrite: canWrite));

  testWidgets('Restic 的狀態：失敗原因、缺件、維護、臺北時間', (tester) async {
    server
      ..restic = resticReply(
        last: resticRun('r2', 'failed', {
          'errorCode': 'repository_locked',
          'maintenanceError': true,
        }),
        good: resticRun('r1', 'success', {
          'snapshotId': '0123456789abcdef0123',
          'knownGaps': 2,
        }),
      )
      ..audit = [
        auditRecord(
          'download_backup',
          'success',
          {},
          const Duration(hours: -1),
        ),
      ];
    await open(tester);
    expect(has('2026/12/24 18:05 那次備份失敗。備份庫正被其他工作鎖定。'), findsOneWidget);
    expect(has('有 2 筆已知歷史缺件'), findsOneWidget);
    expect(has('清理或檢查備份庫時發生錯誤'), findsOneWidget);
    expect(find.text('每 6 小時一次'), findsOneWidget);
    expect(find.text('失敗'), findsOneWidget);
    expect(find.text('2026/12/24 18:05　0123456789ab'), findsOneWidget);
    expect(find.text('2026/12/25 00:00'), findsOneWidget);
    expect(find.text('14 天，至少 8 份'), findsOneWidget);
    expect(has('　下載'), findsOneWidget);
    // 舊的伺服器沒有說密鑰有沒有上鎖，不能替它猜。
    expect(find.text('備份裡的密鑰'), findsNothing);
  });

  testWidgets('Restic 說明備份裡的密鑰有沒有上鎖', (tester) async {
    server.restic = resticReply(
      last: resticRun('r1', 'failed', {
        'errorCode': 'invalid_backup_recipient',
      }),
      sealed: false,
    );
    await open(tester);
    expect(find.text('不會另外上鎖，知道備份密語就看得到'), findsOneWidget);
    expect(has('備份公鑰無效，密鑰無法上鎖'), findsOneWidget);
  });

  testWidgets('Restic 之後的備份會替密鑰上鎖', (tester) async {
    server.restic = resticReply(sealed: true);
    await open(tester);
    expect(find.text('之後的備份會上鎖，要用離線保存的私鑰才打得開'), findsOneWidget);
  });

  testWidgets('Restic 改條件：範圍、沒收到回應時看伺服器', (tester) async {
    await open(tester);
    await press(tester, '改備份條件');
    await type(tester, '保留天數', '0');
    await type(tester, '最低保留份數', '7');
    await press(tester, '儲存備份條件');
    expect(find.text('填 1 到 3,650 的整數。'), findsOneWidget);
    expect(find.text('填 8 到 10,000 的整數。'), findsOneWidget);
    expect(server.to('PUT /api/database/restic'), isEmpty);
    await type(tester, '保留天數', '30');
    await type(tester, '最低保留份數', '10');
    await press(tester, '每 6 小時');
    await press(tester, '每 12 小時');
    server.next['PUT /api/database/restic'] = _lost;
    await press(tester, '儲存備份條件');
    expect(has('伺服器現在還是原本的條件'), findsOneWidget);
    // 回應不見，但其實存好了。
    server.next['PUT /api/database/restic'] = (request) {
      server.restic = resticReply(
        settings: {
          'intervalHours': 12,
          'retentionDays': 30,
          'minimumSnapshots': 10,
        },
      );
      return _lost(request);
    };
    await press(tester, '儲存備份條件');
    expect(find.text('已儲存備份條件。'), findsOneWidget);
    expect(find.text('30 天，至少 10 份'), findsOneWidget);
    expect(server.sent('PUT /api/database/restic'), {
      'enabled': true,
      'intervalHours': 12,
      'retentionDays': 30,
      'minimumSnapshots': 10,
    });
  });

  testWidgets('Restic 立即備份：進行中不能再按，已有備份時說原因', (tester) async {
    await open(tester);
    server.next['POST /api/database/restic'] = (_) => http.Response(
      '{"code":"backup_in_progress","error":"\u5df2\u6709\u5099\u4efd"}',
      409,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    await press(tester, '立即備份');
    expect(has('已有備'), findsOneWidget);
    server.next['POST /api/database/restic'] = _lost;
    await press(tester, '立即備份');
    expect(has('不確定有沒有排進去'), findsOneWidget);
    await press(tester, '立即備份');
    expect(find.text('已排入備份。'), findsOneWidget);
    expect(find.text('等待執行'), findsOneWidget);
    expect(enabled(tester, '立即備份'), isFalse);
    // 伺服器在背景做，畫面自己更新。
    server.restic = resticReply(last: resticRun('new', 'running'));
    await tester.pump(const Duration(seconds: 10));
    await settle(tester);
    expect(find.text('備份中'), findsOneWidget);
    expect(has('伺服器會繼續做完'), findsOneWidget);
  });

  testWidgets('Restic 主機還沒準備好：打不開、不能立即備份', (tester) async {
    server.restic = resticReply(
      configured: false,
      settings: {'enabled': false},
    );
    await open(tester);
    expect(has('主機還沒有準備好'), findsOneWidget);
    expect(enabled(tester, '立即備份'), isFalse);
    await press(tester, '改備份條件');
    await press(tester, '啟用自動備份');
    await press(tester, '儲存備份條件');
    expect(server.sent('PUT /api/database/restic')['enabled'], isFalse);
  });

  testWidgets('MEGA S4 設定：只改前綴不用確認，換位置或金鑰要', (tester) async {
    await open(tester);
    await press(tester, '設定');
    await type(tester, 'Prefix（選填）', 'other');
    await press(tester, '儲存設定');
    expect(server.asked, 0);
    expect(server.sent('PUT /api/database/mega-s4'), {
      'bucket': 'my-backup',
      'region': 'eu-central-1',
      'prefix': 'other',
    });
    expect(find.text('存好設定，馬上生效。'), findsOneWidget);

    await press(tester, '設定');
    await type(tester, 'Secret Access Key', 'top-secret-value');
    server.identity.add(false);
    await press(tester, '儲存設定');
    expect(server.to('PUT /api/database/mega-s4'), hasLength(1));
    await press(tester, '儲存設定');
    expect(server.asked, 2);
    expect(
      server.sent('PUT /api/database/mega-s4')['secretAccessKey'],
      'top-secret-value',
    );
    await press(tester, '設定');
    expect(find.text('top-secret-value'), findsNothing);
    await type(tester, 'Bucket 名稱', 'elsewhere');
    server.next['PUT /api/database/mega-s4'] = _lost;
    await press(tester, '儲存設定');
    expect(server.asked, 3);
    expect(has('伺服器現在的設定是：my-backup、eu-central-1、other'), findsOneWidget);
    expect(find.text('elsewhere'), findsOneWidget);
  });

  testWidgets('MEGA S4 上傳：成功、失敗、不確定後查到', (tester) async {
    await open(tester);
    Future<void> upload() async {
      await press(tester, '上傳一份備份');
      await type(tester, '備份密語', goodPhrase);
      await type(tester, '再次輸入密語', goodPhrase);
      await press(tester, '上傳備份');
    }

    await upload();
    expect(server.sent('POST /api/database/mega-s4'), {
      'passphrase': goodPhrase,
    });
    expect(find.text('已上傳至 my-backup/assetpilot/b.apb'), findsOneWidget);
    server.next['POST /api/database/mega-s4'] = (_) =>
        http.Response('{"code":"backup_failed","error":"x"}', 500);
    await upload();
    expect(has('MEGA S4 備份失敗'), findsOneWidget);
    server.next['POST /api/database/mega-s4'] = _lost;
    await press(tester, '上傳備份');
    expect(has('不確定有沒有上傳完成'), findsOneWidget);
    server.audit = [
      auditRecord('mega_s4_backup', 'success', {
        'bucket': 'my-backup',
        'object_key': 'assetpilot/c.apb',
      }),
    ];
    await tester.pump(const Duration(seconds: 10));
    await settle(tester);
    expect(find.text('已上傳至 my-backup/assetpilot/c.apb'), findsOneWidget);
    expect(has('　上傳到 MEGA S4'), findsOneWidget);
  });

  testWidgets('MEGA S4 沒設定好不能上傳', (tester) async {
    server.mega = {
      ...server.mega,
      'configured': false,
      'bucket': '',
      'missing': ['a', 'b', 'c'],
    };
    await open(tester);
    expect(has('還少 3 項設定'), findsOneWidget);
    expect(find.text('還沒設定'), findsWidgets);
    expect(enabled(tester, '上傳一份備份'), isFalse);
  });

  testWidgets('後台只能看：沒有按鈕，不讀自動備份', (tester) async {
    server.site.beAdmin(superAdmin: false);
    await open(tester, canWrite: false);
    expect(find.text('自動備份的狀態只有超級管理員看得到。'), findsOneWidget);
    expect(find.text('沒有紀錄'), findsOneWidget);
    expect(find.text('MEGA S4 雲端備份'), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
    expect(server.to('GET /api/database/restic'), isEmpty);
    expect(server.requests.where((r) => r.method != 'GET'), isEmpty);
  });

  testWidgets('離線和舊伺服器：留著讀到的，說明原因', (tester) async {
    await open(tester);
    server.site.down = true;
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(has('更新不到最新狀態'), findsOneWidget);
    expect(find.text('每 6 小時一次'), findsOneWidget);
    server.site.down = false;
    http.Response old(http.Request _) => http.Response('<html></html>', 404);
    server.next['GET /api/database/restic'] = old;
    await open(tester);
    expect(has('伺服器還是舊的版本'), findsOneWidget);
  });

  testWidgets('照片金鑰的步驟在 App 裡看得到', (tester) async {
    final site = server.site;
    (site.admin['photos'] as Json)['encryptionEnabled'] = false;
    await site.install();
    await openPage(tester, const PhotosSection(canWrite: true));
    await press(tester, '怎麼設定');
    expect(has('用下面的指令產生一組金鑰'), findsOneWidget);
    expect(find.text('PHOTO_MASTER_KEY'), findsOneWidget);
    expect(find.text('openssl rand -base64 32'), findsOneWidget);
  });
}
