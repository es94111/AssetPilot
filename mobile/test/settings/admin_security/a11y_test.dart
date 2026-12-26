// 每一個能按的都夠大、讀得出名稱。
import 'package:assetpilot/screens/admin/audit_section.dart';
import 'package:assetpilot/screens/admin/certs_section.dart';
import 'package:assetpilot/screens/admin/keys_section.dart';
import 'package:assetpilot/screens/admin/logins_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'security_fixture.dart';

void main() {
  testWidgets('觸控大小與名稱', (tester) async {
    final server = SecurityServer()
      ..logins = [for (var i = 0; i < 60; i++) adminLogin(i)]
      ..audit = [
        for (var i = 0; i < 60; i++) auditLog(i, 'admin.user.role_change'),
      ]
      ..keys = keyStatus(
        schedules: [keySchedule('jwt', enabled: true, days: 90)],
        rotations: [rotation('jwt', 'running', scanned: 9, done: 3)],
      )
      ..certs = {
        'originCert': cert(),
        'originKeyExists': true,
        'originCa': cert(),
      };
    await server.install();
    final handle = tester.ensureSemantics();
    for (final (page, steps) in <(Widget, List<String>)>[
      (const LoginsSection(canWrite: true), []),
      (const LoginsSection(canWrite: true), ['選取']),
      (const LoginsSection(canWrite: true), ['篩選']),
      (const AuditSection(canWrite: true), []),
      (const AuditSection(canWrite: true), ['篩選']),
      (const KeysSection(canWrite: true), []),
      (const CertsSection(canWrite: true), ['貼上新的憑證或私鑰']),
    ]) {
      await openPage(tester, page);
      for (final step in steps) {
        await press(tester, step);
      }
      for (final rule in [
        androidTapTargetGuideline,
        labeledTapTargetGuideline,
      ]) {
        await expectLater(
          tester,
          meetsGuideline(rule),
          reason: '${page.runtimeType} $steps',
        );
      }
    }
    handle.dispose();
  });

  testWidgets('選取時讀得出有沒有選', (tester) async {
    final server = SecurityServer()..logins = [adminLogin(0), adminLogin(2)];
    await server.install();
    final handle = tester.ensureSemantics();
    await openPage(tester, const LoginsSection(canWrite: true));
    await press(tester, '選取');
    await press(tester, find.byKey(const ValueKey('login-la_0')));
    for (final (id, on) in [('la_0', true), ('la_2', false)]) {
      expect(
        tester.getSemantics(find.byKey(ValueKey('login-$id'))),
        isSemantics(hasCheckedState: true, isChecked: on, hasTapAction: true),
      );
    }
    handle.dispose();
  });
}
