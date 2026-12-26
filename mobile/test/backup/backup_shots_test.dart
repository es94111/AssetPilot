// 備份與還原的圖。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'dart:async';

import 'package:assetpilot/screens/admin/backup_section.dart';
import 'package:assetpilot/screens/transfer/backup/backup_watch.dart';
import 'package:assetpilot/screens/transfer/site_backup.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../reports/report_shell.dart';
import '../settings/settings_shots_test.dart'
    show draw, looks, settle, tallIos, tallNarrow, tallPad;
import '../settings/steps.dart' show type;
import 'backup_fixture.dart';

const _phones = [
  (Device.iphone, Brightness.light, 1.0),
  (Device.android, Brightness.dark, 1.0),
  (tallNarrow, Brightness.light, 2.0),
];

/// 捲到看得見再按，手機一頁放不下全部的卡片。
Future<void> tapText(WidgetTester tester, String text) async {
  await reach(tester, text);
  await tester.tap(find.text(text).last);
  await settle(tester);
}

Future<void> reach(WidgetTester tester, String text) async {
  final list = find.byWidgetPredicate(
    (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
  );
  for (var i = 0; i < 40 && find.text(text).evaluate().isEmpty; i++) {
    await tester.drag(list.last, const Offset(0, -300), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.ensureVisible(find.text(text).last);
  await tester.pump();
}

void main() {
  late BackupServer server;
  setUp(() async {
    server = BackupServer();
    await server.install();
  });

  Widget page() => const BackupSection(canWrite: true);

  /// 上一張圖送出的那一次不要留下來。
  Widget fresh() {
    BackupWatch.restore.reset();
    SharedPreferences.setMockInitialValues({});
    return page();
  }

  /// 「匯入匯出」裡的樣子。
  Widget transfer() => ApScaffold(
    title: '匯入匯出',
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: const [SiteBackup(canChange: true)],
    ),
  );

  void busy() {
    server
      ..restic = resticReply(
        last: resticRun('r2', 'failed', {
          'errorCode': 'database_connection_failed',
          'maintenanceError': true,
        }),
        good: resticRun('r1', 'success', {
          'snapshotId': '0123456789abcdef0123',
          'knownGaps': 2,
        }),
      )
      ..audit = [
        auditRecord('mega_s4_backup', 'success', {}, const Duration(hours: -9)),
      ];
  }

  testWidgets('後台的備份', (tester) async {
    await draw(tester, 'section', page, looks);
    busy();
    await draw(tester, 'section-failed', page, [
      looks.first,
      (tallNarrow, Brightness.light, 2.0),
    ]);
    server.site.beAdmin(superAdmin: false);
    await draw(
      tester,
      'section-viewer',
      () => const BackupSection(canWrite: false),
      looks.take(1),
    );
  });

  testWidgets('匯入匯出裡的備份', (tester) async {
    await draw(tester, 'transfer', transfer, [
      (tallIos, Brightness.light, 1.0),
      (tallPad, Brightness.light, 1.0),
    ]);
  });

  testWidgets('還原與下載', (tester) async {
    Future<void> choose() async {
      server.picks('assetpilot-postgres-backup-20261224.apb', [
        ...BackupServer.apb(),
      ], size: 48 * 1024 * 1024);
      await tapText(tester, '選擇備份檔案');
    }

    await draw(tester, 'restore', page, [
      ..._phones,
      (tallIos, Brightness.light, 1.0),
      (phoneWide, Brightness.light, 1.0),
      (Device.tablet, Brightness.light, 1.0),
    ], act: choose);
    server.onRestore = (progress) {
      progress(20 * 1024 * 1024, 48 * 1024 * 1024);
      return Completer<Object?>().future;
    };
    await draw(
      tester,
      'restore-sending',
      fresh,
      _phones,
      act: () async {
        await choose();
        for (final (label, text) in [
          ('備份密語', goodPhrase),
          ('輸入「還原」才能繼續', '還原'),
        ]) {
          await reach(tester, label);
          await type(tester, label, text);
        }
        await tapText(tester, '還原整個網站');
      },
    );
    BackupWatch.restore.reset();
    await draw(
      tester,
      'download',
      fresh,
      _phones,
      act: () async {
        await tapText(tester, '下載加密備份');
        await tapText(tester, '下載備份');
      },
    );
  });

  testWidgets('還原的結果', (tester) async {
    await draw(
      tester,
      'unsure',
      page,
      looks.take(1),
      act: () async {
        await BackupWatch.restore.begin();
        BackupWatch.restore.lost();
        await settle(tester);
      },
    );
    for (final (name, outcome) in [
      ('done', restoreDone(snapshotPath, signIn: true)),
      ('failed', restoreFailed('資料庫還原失敗，已回復至還原前的狀態。', snapshotPath)),
    ]) {
      await draw(
        tester,
        name,
        page,
        _phones,
        act: () async {
          BackupWatch.restore.reset();
          await BackupWatch.restore.finish(outcome);
          await settle(tester);
        },
      );
    }
    BackupWatch.restore.reset();
  });

  testWidgets('改條件與 MEGA S4 設定', (tester) async {
    await draw(
      tester,
      'restic-edit',
      page,
      _phones,
      act: () async {
        await tapText(tester, '改備份條件');
      },
    );
    await draw(
      tester,
      'mega-edit',
      page,
      _phones,
      act: () async {
        await tapText(tester, '設定');
      },
    );
  });
}
