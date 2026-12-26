// 金鑰輪替與網站憑證的圖。平常只檢查不溢出，設了 AP_SHOTS 才存圖。
import 'package:assetpilot/screens/admin/certs_section.dart';
import 'package:assetpilot/screens/admin/keys_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../reports/report_shell.dart';
import '../settings_shots_test.dart'
    show draw, tallIos, tallNarrow, tallPad, tapText;
import 'security_fixture.dart' hide settle;

const _tall = [
  (tallIos, Brightness.light, 1.0),
  (tallIos, Brightness.dark, 1.0),
  (tallNarrow, Brightness.light, 2.0),
  (Device.narrow, Brightness.light, 1.0),
  (tallPad, Brightness.light, 1.0),
];

const _pem = '-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----';

void main() {
  late SecurityServer server;
  setUp(() async {
    server = SecurityServer();
    await server.install();
  });

  testWidgets('金鑰輪替', (tester) async {
    Widget page() => const KeysSection(canWrite: true);
    server.keys = keyStatus(enabled: false);
    await draw(tester, 'keys-off', page, _tall.take(1));
    server.keys = keyStatus();
    await draw(tester, 'keys', page, _tall);
    server.keys = keyStatus(
      backup: true,
      expected: 3,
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
          'expectedCount': 3,
          'observedCount': 2,
          'readyCount': 1,
          'failedCount': 1,
        },
      ],
    );
    await draw(tester, 'keys-busy', page, _tall);
    await draw(
      tester,
      'keys-viewer',
      () => const KeysSection(canWrite: false),
      _tall.take(1),
    );
    server.keys = keyStatus();
    await draw(
      tester,
      'keys-open',
      page,
      _tall.take(3),
      act: () async {
        await tapText(tester, '自動換「登入」');
        await tapText(tester, '我確認資料庫備份已經設定好，而且試過可以還原');
        await tapText(tester, '存好修改');
      },
    );
  });

  testWidgets('網站憑證', (tester) async {
    Widget page() => const CertsSection(canWrite: true);
    await draw(tester, 'certs-none', page, _tall.take(1));
    server.certs = {
      'originCert': cert(to: 'Jan  5 00:00:00 2027 GMT'),
      'originKeyExists': true,
      'originCa': cert(),
    };
    await draw(tester, 'certs', page, _tall);
    Future<void> paste() async {
      await tapText(tester, '貼上新的憑證或私鑰');
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), _pem);
      await tester.enterText(
        fields.at(1),
        _pem.replaceAll('CERTIFICATE', 'PRIVATE KEY'),
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump(const Duration(milliseconds: 300));
    }

    await draw(tester, 'certs-paste', page, _tall, act: paste);
    await draw(
      tester,
      'certs-replace',
      page,
      _tall.take(1),
      act: () async {
        await paste();
        await tapText(tester, '換上');
      },
    );
    await draw(
      tester,
      'certs-key',
      page,
      _tall.take(3),
      act: () => tapText(tester, '刪除私鑰'),
    );
  });
}
