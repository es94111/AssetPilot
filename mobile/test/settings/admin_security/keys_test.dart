// 金鑰輪替：狀態、進度、暫停與恢復、自動輪替設定。
import 'package:assetpilot/screens/admin/keys_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'security_fixture.dart';

const _path = '/api/admin/keyring-rotation';

void main() {
  late SecurityServer server;
  setUp(() async {
    server = SecurityServer();
    await server.install();
  });

  Future<void> open(WidgetTester tester, {bool canWrite = true}) =>
      openPage(tester, KeysSection(canWrite: canWrite));

  testWidgets('還沒啟用：說清楚，沒有設定可以改', (tester) async {
    server.keys = keyStatus(enabled: false);
    await open(tester);
    expect(has('還沒啟用金鑰輪替'), findsOneWidget);
    expect(find.text('自動輪替設定'), findsNothing);
    expect(find.text('執行中的伺服器'), findsNothing);
    await press(tester, '怎麼設定');
    expect(find.text('KEYRING_ROOT_KEK').hitTestable(), findsOneWidget);
  });

  testWidgets('伺服器還沒有這個功能：說要先更新', (tester) async {
    server.refused['GET $_path'] = (405, {'error': 'Method Not Allowed'});
    await open(tester);
    expect(has('伺服器還是舊的版本'), findsOneWidget);
  });

  testWidgets('金鑰設定壞了：寫白話，不能改設定', (tester) async {
    server.keys = keyStatus(
      enabled: false,
      error: 'KEYRING_CONFIGURATION_FAILED',
    );
    await open(tester);
    expect(has('檢查主機上的金鑰設定'), findsOneWidget);
    expect(has('啟用金鑰輪替以後，才能在這裡設定'), findsOneWidget);
    expect(find.text('存好修改'), findsNothing);
  });

  testWidgets('打開自動輪替：要確認備份，再看一次會發生什麼才送出', (tester) async {
    await open(tester);
    expect(find.text('還沒有金鑰'), findsOneWidget);
    await press(tester, '自動換「登入」');
    await press(tester, '存好修改');
    expect(has('先勾選確認備份'), findsOneWidget);
    expect(server.writes, isEmpty);
    await press(tester, '我確認資料庫備份已經設定好，而且試過可以還原');
    await type(tester, '「登入」多久換一次', '0');
    await press(tester, '存好修改');
    expect(find.text('填 1 到 3650 的整數。'), findsOneWidget);
    await type(tester, '「登入」多久換一次', '45');
    await type(tester, '應該有幾台伺服器', '101');
    await press(tester, '存好修改');
    expect(find.text('填 1 到 100 的整數。'), findsOneWidget);
    await type(tester, '應該有幾台伺服器', '2');
    await press(tester, '存好修改');
    expect(find.text('打開自動輪替？'), findsOneWidget);
    expect(find.text('登入：每 45 天'), findsOneWidget);
    expect(server.writes, isEmpty);
    await press(tester, '打開');
    expect(server.sent('PUT $_path').single, {
      'expectedInstanceCount': 2,
      'backupConfirmed': true,
      'schedules': [
        {'purpose': 'jwt', 'enabled': true, 'intervalDays': 45},
        {'purpose': 'api-token', 'enabled': false, 'intervalDays': 365},
        {'purpose': 'photo', 'enabled': false, 'intervalDays': 365},
      ],
    });
    expect(find.text('已存好'), findsOneWidget);
    expect(has('每 45 天自動換，下次是'), findsOneWidget);
    expect(has('確認過備份可以用'), findsWidgets);
    expect(has('只看到 1 台，設定是 2 台'), findsOneWidget);
  });

  testWidgets('伺服器拒絕時寫白話，修改都還在', (tester) async {
    server
      ..keys = keyStatus(backup: true)
      ..refused['PUT $_path'] = (
        409,
        {'error': 'No active photo key', 'code': 'ACTIVE_KEY_MISSING'},
      );
    await open(tester);
    await press(tester, '自動換「照片」');
    await press(tester, '存好修改');
    await press(tester, '打開');
    expect(has('還沒有可以用的金鑰，不能開始換'), findsOneWidget);
    await press(tester, '先不要');
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('繼續編輯'), findsOneWidget);
  });

  testWidgets('沒收到回應：重新讀取狀態，不說已存好', (tester) async {
    server
      ..keys = keyStatus(backup: true)
      ..lost.add('PUT $_path');
    await open(tester);
    await type(tester, '應該有幾台伺服器', '3');
    final before = server.reads(_path).length;
    await press(tester, '存好修改');
    expect(has('不確定有沒有做完'), findsOneWidget);
    expect(find.text('已存好'), findsNothing);
    expect(server.reads(_path).length, before + 1);
    expect(has('應該有 3 台'), findsOneWidget);
  });

  testWidgets('伺服器要求先確認是本人：確認完再送，沒通過就停下來', (tester) async {
    server
      ..identity = false
      ..keys = keyStatus(backup: true)
      ..refused['PUT $_path'] = (
        403,
        {'error': '請重新登入', 'reauthRequired': true},
      );
    await open(tester);
    await type(tester, '應該有幾台伺服器', '3');
    await press(tester, '存好修改');
    expect(server.identityAsked, 1);
    expect(has('要先確認是你本人'), findsOneWidget);
    server
      ..identity = true
      ..refused['PUT $_path'] = (
        403,
        {'error': '請重新登入', 'reauthRequired': true},
      );
    await press(tester, '存好修改');
    expect(server.sent('PUT $_path'), hasLength(3));
    expect(find.text('已存好'), findsOneWidget);
  });

  testWidgets('進度：等副本、重新加密、停住與錯誤', (tester) async {
    server.keys = keyStatus(
      backup: true,
      expected: 2,
      online: 2,
      schedules: [
        keySchedule('jwt', enabled: true, days: 90),
        keySchedule('api-token', enabled: true),
        keySchedule(
          'photo',
          enabled: true,
          paused: true,
          code: 'ROTATION_BATCH_FAILED',
        ),
      ],
      rotations: [
        rotation('jwt', 'prepared'),
        rotation('api-token', 'running', scanned: 2000, done: 1234),
        rotation('photo', 'paused', scanned: 30, done: 12),
      ],
      readiness: [
        {
          'rotationId': 'rot_jwt',
          'expectedCount': 2,
          'observedCount': 2,
          'readyCount': 1,
          'failedCount': 1,
        },
      ],
    );
    await open(tester);
    expect(has('讀得到新金鑰，1/2 台好了'), findsOneWidget);
    expect(has('1 台讀不到'), findsOneWidget);
    expect(has('已經重新加密 1,234 筆，會自己做完'), findsOneWidget);
    expect(has('停在這一步，已經重新加密 12 筆'), findsOneWidget);
    expect(has('重新加密到一半出錯'), findsOneWidget);
    expect(find.text('恢復'), findsOneWidget);

    // 進行中離開不用擋；回來看到的是伺服器現在的樣子。
    server.keys = {
      ...server.keys,
      'rotations': [
        rotation('api-token', 'running', scanned: 2000, done: 1999),
      ],
    };
    await tester.pump(const Duration(seconds: 30));
    await settle(tester);
    expect(has('已經重新加密 1,999 筆'), findsOneWidget);
    expect(has('台好了'), findsNothing);
  });

  testWidgets('暫停要確認，恢復直接做；報讀說得出是哪一種', (tester) async {
    server.keys = keyStatus(
      backup: true,
      schedules: [keySchedule('jwt', enabled: true, days: 90)],
    );
    await open(tester);
    expect(find.bySemanticsLabel('暫停：登入'), findsOneWidget);
    await press(tester, '暫停');
    expect(find.text('暫停「登入」的輪替？'), findsOneWidget);
    expect(has('時間到了也不會開始'), findsOneWidget);
    expect(server.writes, isEmpty);
    await press(tester, '暫停');
    expect(server.sent('POST $_path').last, {
      'purpose': 'jwt',
      'action': 'pause',
    });
    expect(find.text('「登入」已暫停'), findsOneWidget);
    expect(has('已暫停'), findsNWidgets(2));
    await press(tester, '恢復');
    expect(server.sent('POST $_path').last, {
      'purpose': 'jwt',
      'action': 'resume',
    });
    expect(find.text('「登入」已恢復'), findsOneWidget);
  });

  testWidgets('只能看的管理員：看得到狀態，沒有按鈕與設定', (tester) async {
    server.keys = keyStatus(
      schedules: [keySchedule('jwt', enabled: true, days: 90)],
    );
    await open(tester, canWrite: false);
    expect(has('每 90 天自動換'), findsOneWidget);
    expect(find.text('執行中的伺服器'), findsOneWidget);
    expect(find.text('暫停'), findsNothing);
    expect(find.text('自動輪替設定'), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });
}
