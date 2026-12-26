// 下載與還原整站：每一道確認、不確定時向伺服器查、不說錯結果。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/transfer/backup/backup_watch.dart';
import 'package:assetpilot/screens/transfer/site_backup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../settings/steps.dart' hide Json, SettingsServer, ago;
import 'backup_fixture.dart';

void main() {
  late BackupServer server;
  setUp(() async {
    server = BackupServer();
    await server.install();
  });

  Future<void> open(WidgetTester tester, {bool canChange = true}) => openPage(
    tester,
    Scaffold(
      body: SingleChildScrollView(child: SiteBackup(canChange: canChange)),
    ),
  );

  Future<void> choose(WidgetTester tester, [String name = 'site.apb']) async {
    server.picks(
      name,
      name.endsWith('.apb') ? BackupServer.apb() : '-- AssetPilot'.codeUnits,
    );
    await open(tester);
    await press(tester, '選擇備份檔案');
  }

  Future<void> fill(WidgetTester tester, [String phrase = goodPhrase]) async {
    await type(tester, '備份密語', phrase);
    await type(tester, '輸入「還原」才能繼續', '還原');
  }

  /// 整個檔案都送出了，回應不見了。
  Future<void> loseReply(WidgetTester tester) async {
    server.onRestore = (progress) async {
      progress(504, 504);
      throw ApiException(0, '無法連線');
    };
    await choose(tester);
    await fill(tester);
    await press(tester, '還原整個網站');
  }

  Future<void> tick(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 10));
    await settle(tester);
  }

  testWidgets('下載：檢查密語、確認身分、存檔', (tester) async {
    await open(tester);
    await press(tester, '下載加密備份');
    await type(tester, '備份密語', 'short');
    await press(tester, '下載備份');
    expect(has('請使用至少 16 個字元'), findsOneWidget);
    await type(tester, '備份密語', goodPhrase);
    await type(tester, '再次輸入密語', 'another');
    await press(tester, '下載備份');
    expect(find.text('兩次輸入的密語不一致。'), findsOneWidget);
    expect(server.asked, 0);

    await type(tester, '再次輸入密語', goodPhrase);
    server.identity.add(false);
    await press(tester, '下載備份');
    expect(server.downloads, isEmpty);
    await press(tester, '下載備份');
    expect(server.downloads, [goodPhrase]);
    expect(server.files.saved.single.name, 'assetpilot-postgres-backup-1.apb');
    expect(server.files.saved.single.bytes, BackupServer.apb());
    expect(has('備份下載好了'), findsOneWidget);
  });

  testWidgets('下載：進度、斷線、不是備份檔、沒有選位置', (tester) async {
    await open(tester);
    await press(tester, '下載加密備份');
    await type(tester, '備份密語', goodPhrase);
    await type(tester, '再次輸入密語', goodPhrase);
    final hold = Completer<List<int>>();
    server.onDownload = (progress) {
      progress(3 * 1024 * 1024);
      return hold.future;
    };
    await press(tester, '下載備份');
    expect(has('已經收到 3.0 MB'), findsOneWidget);
    await press(tester, '下載備份');
    expect(server.downloads, hasLength(1), reason: '進行中不能再送一次');
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(has('已經收到'), findsOneWidget, reason: '進行中不能離開');
    hold.completeError(ApiException(0, '斷線'));
    await settle(tester);
    expect(has('網路中斷，沒有下載成功'), findsOneWidget);

    server.onDownload = (_) async => '<html>登入 Wi-Fi</html>'.codeUnits;
    await press(tester, '下載備份');
    expect(has('收到的不是備份檔'), findsOneWidget);
    expect(server.files.saved, isEmpty);

    server
      ..onDownload = null
      ..files.saves = false;
    await press(tester, '下載備份');
    expect(has('備份沒有留下來'), findsOneWidget);
    server.onDownload = (_) async =>
        throw ApiException(422, '目前資料庫超過備份的 SQL 大小', code: 'x');
    await press(tester, '下載備份');
    expect(has('目前資料庫超過備份'), findsOneWidget);
  });

  testWidgets('還原：打字、密語、身分都過了才送出，完成後只能重新登入', (tester) async {
    await choose(tester);
    expect(find.text('用備份蓋掉整個網站？'), findsOneWidget);
    expect(has('備份之後新增或修改的都會不見'), findsOneWidget);
    expect(has('伺服器會先用下面的密語把現在的資料另存一份副本'), findsOneWidget);
    expect(has('還原期間所有人都不能使用'), findsOneWidget);
    expect(find.text('site.apb'), findsOneWidget);
    expect(find.text('再次輸入密語'), findsNothing);
    expect(enabled(tester, '還原整個網站'), isFalse);
    await type(tester, '輸入「還原」才能繼續', '還');
    expect(enabled(tester, '還原整個網站'), isFalse);
    await fill(tester, 'short');
    await press(tester, '還原整個網站');
    expect(has('請使用至少 16 個字元'), findsOneWidget);
    await fill(tester);
    server.identity.add(false);
    await press(tester, '還原整個網站');
    expect(server.restores, isEmpty, reason: '沒有確認身分');

    final hold = Completer<Object?>();
    late void Function(int, int) progress;
    server.onRestore = (report) {
      progress = report;
      return hold.future;
    };
    await press(tester, '還原整個網站');
    progress(5 * 1024 * 1024, 20 * 1024 * 1024);
    await settle(tester);
    expect(has('已經傳了 5.0 MB，共 20.0 MB'), findsOneWidget);
    await press(tester, '還原整個網站');
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(server.restores, [('site.apb', goodPhrase)]);
    progress(20 * 1024 * 1024, 20 * 1024 * 1024);
    await settle(tester);
    expect(has('伺服器正在還原'), findsOneWidget);
    // 還原後登入可能失效，這段時間別的卡片不能去問。
    final before = server.requests.length;
    await tick(tester);
    expect(server.requests, hasLength(before));
    hold.complete(BackupServer.restored);
    await settle(tester);

    expect(find.text('還原好了，請重新登入'), findsOneWidget);
    expect(has(snapshotPath), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('還原好了，請重新登入'), findsOneWidget);
    expect(ApiClient.instance.isLoggedIn, isTrue);
    await press(tester, '重新登入');
    expect(ApiClient.instance.isLoggedIn, isFalse);
    expect(find.text('還原好了，請重新登入'), findsNothing);
  });

  testWidgets('舊版 .sql 要設新密語；不能用的檔案不打開', (tester) async {
    await choose(tester, 'old.sql');
    expect(has('請設定一組新密語'), findsOneWidget);
    await fill(tester);
    await press(tester, '還原整個網站');
    expect(find.text('兩次輸入的密語不一致。'), findsOneWidget);
    await type(tester, '再次輸入密語', goodPhrase);
    server.identity.add(false);
    await press(tester, '還原整個網站');
    expect(server.asked, 1);

    server.picks('photo.jpg', [1, 2, 3, 4]);
    await open(tester);
    await press(tester, '選擇備份檔案');
    expect(has('請選擇完整且支援的'), findsOneWidget);
    server.picks('big.apb', BackupServer.apb(), size: 300 * 1024 * 1024);
    await press(tester, '選擇備份檔案');
    expect(has('備份大小超過上限'), findsOneWidget);
    server.files.next = null;
    await press(tester, '選擇備份檔案');
    expect(find.text('用備份蓋掉整個網站？'), findsNothing);
    expect(server.restores, isEmpty);
  });

  testWidgets('密語錯：留在原地可以再試，沒有把密語留在手機', (tester) async {
    server.onRestore = (_) async => throw ApiException(
      400,
      '無法解密備份。請確認密語和檔案是否完整。',
      code: 'decryption_failed',
    );
    await choose(tester);
    await fill(tester);
    await press(tester, '還原整個網站');
    expect(has('無法解密備份'), findsOneWidget);
    expect(BackupWatch.restore.busy, isFalse);
    final saved = await SharedPreferences.getInstance();
    for (final key in saved.getKeys()) {
      expect('${saved.get(key)}', isNot(contains(goodPhrase)));
    }
    server.onRestore = null;
    await press(tester, '還原整個網站');
    expect(find.text('還原好了，請重新登入'), findsOneWidget);
  });

  testWidgets('伺服器說太久沒登入：再確認一次才重送', (tester) async {
    server.onRestore = (_) async {
      if (server.restores.length == 1) {
        throw ApiException(403, '請重新登入', reauthRequired: true);
      }
      return BackupServer.restored;
    };
    await choose(tester);
    await fill(tester);
    await press(tester, '還原整個網站');
    expect(server.asked, 2);
    expect(server.restores, hasLength(2));
  });

  testWidgets('動手以後才失敗：寫出副本在哪裡', (tester) async {
    server
      ..onRestore = ((_) async => throw ApiException(
        422,
        '資料庫還原失敗，已回復至還原前的狀態。',
        code: 'RESTORE_FAILED_ROLLED_BACK',
      ))
      ..audit = [
        auditRecord('restore_failed', 'rolled_back', {
          'failure_stage': 'restore_postgres_sql',
          'before_restore_path': snapshotPath,
        }),
      ];
    await choose(tester);
    await fill(tester);
    await press(tester, '還原整個網站');
    expect(find.text('用備份蓋掉整個網站？'), findsNothing);
    expect(has('沒有還原成功\n資料庫還原失敗，已回復'), findsOneWidget);
    expect(has(snapshotPath), findsOneWidget);
  });

  testWidgets('資料庫沒有救回來、操作紀錄也讀不到：照回應說的寫出副本在哪裡', (tester) async {
    server.onRestore = (_) async {
      server.site.down = true;
      throw ApiException(
        500,
        '無法自動回復，請使用還原前的加密副本復原。',
        code: 'RESTORE_FAILED_DB_UNKNOWN',
        snapshotPath: snapshotPath,
      );
    };
    await choose(tester);
    await fill(tester);
    await press(tester, '還原整個網站');
    expect(has('請使用還原前的加密副本復原'), findsOneWidget);
    expect(has(snapshotPath), findsOneWidget);
  });

  testWidgets('送出以前就連不上：說還沒有開始', (tester) async {
    await choose(tester);
    await fill(tester);
    server.site.down = true;
    await press(tester, '還原整個網站');
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(has('還沒有開始'), findsOneWidget);
    expect(server.restores, isEmpty);
    expect(BackupWatch.restore.busy, isFalse);
  });

  testWidgets('檔案沒有傳完就斷線：一定沒有還原，直接說，填的都還在', (tester) async {
    await choose(tester);
    await fill(tester);
    for (final sent in [null, 100]) {
      server.onRestore = (progress) async {
        if (sent != null) progress(sent, 504);
        throw ApiException(0, '無法連線');
      };
      await press(tester, '還原整個網站');
      expect(has('備份沒有傳完，所以沒有還原，資料沒有改變'), findsOneWidget);
      expect(BackupWatch.restore.busy, isFalse, reason: '不用再查');
      expect(enabled(tester, '還原整個網站'), isTrue);
    }
    server.onRestore = null;
    await press(tester, '還原整個網站');
    expect(server.restores.last, ('site.apb', goodPhrase));
    expect(find.text('還原好了，請重新登入'), findsOneWidget);
  });

  testWidgets('管理員調過伺服器時間：還是查得到這一次的結果', (tester) async {
    server.shifted = const Duration(hours: 3);
    await loseReply(tester);
    server.audit = [
      auditRecord('restore_backup', 'success', {
        'before_restore_path': snapshotPath,
      }),
    ];
    await tick(tester);
    expect(find.text('還原好了，請重新登入'), findsOneWidget);
  });

  testWidgets('沒收到回應：鎖住還原，自己查到真的結果', (tester) async {
    // 舊的紀錄不能當成這一次的。
    server.audit = [
      auditRecord('restore_backup', 'success', {}, const Duration(days: -1)),
    ];
    await loseReply(tester);
    expect(has('不確定有沒有還原完成'), findsOneWidget);
    expect(enabled(tester, '選擇備份檔案'), isFalse);
    server.paused = true;
    await tick(tester);
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(has('伺服器現在暫停使用'), findsOneWidget);
    expect(enabled(tester, '選擇備份檔案'), isFalse);
    server
      ..paused = false
      ..audit = [
        auditRecord('restore_backup', 'success', {
          'before_restore_path': snapshotPath,
        }),
      ];
    await tick(tester);
    expect(find.text('還原好了，請重新登入'), findsOneWidget);
    expect(has(snapshotPath), findsOneWidget);
  });

  testWidgets('沒收到回應：查到是沒有傳完，或根本沒有開始', (tester) async {
    await loseReply(tester);
    server.audit = [
      auditRecord('restore_failed', 'failed', {
        'failure_stage': 'pre_validation',
        'failure_reason': 'incomplete_upload',
      }),
    ];
    await press(tester, '現在查');
    expect(has('備份沒有傳完，所以沒有還原，資料沒有改變'), findsOneWidget);
    expect(enabled(tester, '選擇備份檔案'), isTrue);

    server.audit = [];
    var clock = DateTime(2026);
    BackupWatch.clock = () => clock;
    await loseReply(tester);
    expect(has('不確定有沒有還原完成'), findsOneWidget);
    clock = clock.add(const Duration(minutes: 5));
    await tick(tester);
    expect(has('可能沒有開始'), findsOneWidget);
    expect(enabled(tester, '選擇備份檔案'), isTrue);
  });

  testWidgets('App 被關掉再打開、換人登入', (tester) async {
    await loseReply(tester);
    // 重新開 App：記憶體裡的都沒了，手機上只留是誰、什麼時候。
    BackupWatch.restore.reset();
    final id = server.site.user['id'];
    server.site.user['id'] = 'someone';
    await open(tester);
    expect(has('不確定有沒有還原完成'), findsNothing, reason: '不是他做的');

    server.site.user['id'] = id;
    BackupWatch.restore.reset();
    server.audit = [
      auditRecord('restore_failed', 'failed', {
        'failure_stage': 'rollback_postgres_sql',
        'before_restore_path': snapshotPath,
      }),
    ];
    await open(tester);
    expect(has('無法自動換回來'), findsOneWidget);
    expect(has(snapshotPath), findsOneWidget);

    server.audit = [];
    await loseReply(tester);
    BackupWatch.restore.reset();
    server.audit = [auditRecord('restore_backup', 'success', {})];
    await open(tester);
    expect(has('還原好了\n網站現在是備份當時的內容'), findsOneWidget);
    expect(find.text('重新登入'), findsNothing);
  });

  testWidgets('還原後登入失效：說明原因，紀錄留著下次查', (tester) async {
    await loseReply(tester);
    server.signedOut = true;
    await tick(tester);
    expect(has('可能是網站已經還原完成'), findsOneWidget);
    expect(ApiClient.instance.isLoggedIn, isFalse);
    expect(
      (await SharedPreferences.getInstance()).getString(
        'assetpilot.siteBackup.restore',
      ),
      isNotNull,
    );
  });

  testWidgets('按鈕夠大、都有名稱、看得清楚', (tester) async {
    final handle = tester.ensureSemantics();
    Future<void> check() async {
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    }

    await open(tester);
    await check();
    await choose(tester);
    await fill(tester);
    await settle(tester); // 按鈕換顏色要一點時間
    await check();
    handle.dispose();
  });

  testWidgets('只能看的管理員只有 MEGA S4 的狀態', (tester) async {
    await open(tester, canChange: false);
    expect(find.text('MEGA S4 雲端備份'), findsOneWidget);
    expect(find.text('只有超級管理員可以上傳或更改設定。'), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
    expect(find.text('備份整個網站'), findsNothing);
    expect(server.to('GET /api/database/restic'), isEmpty);
  });
}
