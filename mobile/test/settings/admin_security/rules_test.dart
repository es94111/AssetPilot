// 紀錄的篩選與匯出、金鑰輪替的設定與進度。數字和網頁的 tests/lib/adminRows.test.ts 相同。
import 'package:assetpilot/screens/admin/admin_words.dart';
import 'package:assetpilot/screens/admin/audit_details.dart';
import 'package:assetpilot/screens/admin/audit_rows.dart';
import 'package:assetpilot/screens/admin/key_plan.dart';
import 'package:assetpilot/screens/admin/login_rows.dart';
import 'package:flutter_test/flutter_test.dart';

import '../settings_fixture.dart';

Json login(String id, String at, [Json extra = const {}]) => {
  'id': id,
  'loginAt': DateTime.parse(at).millisecondsSinceEpoch,
  'ipAddress': '1.1.1.1',
  'country': 'TW',
  'loginMethod': 'google',
  'device': 'Chrome',
  'userAgent': '',
  'email': 'a@b.com',
  'displayName': '王',
  'isSuccess': true,
  ...extra,
};

Json status([Json extra = const {}]) => {
  'keyringEnabled': true,
  'keyringErrorCode': '',
  'expectedInstanceCount': 2,
  'backupConfirmedAt': 0,
  'schedules': [
    {'purpose': 'jwt', 'enabled': true, 'paused': false, 'intervalDays': 60},
  ],
  ...extra,
};

void main() {
  // 帳本時區固定是台北，和測試的電腦在哪個時區無關。
  setUp(() => SettingsServer().install());

  test('登入紀錄的日期用帳本時區的整天', () {
    final logs = [
      login('1', '2026-12-23T15:59:00Z'),
      login('2', '2026-12-23T16:00:00Z'),
      login('3', '2026-12-24T15:59:59Z', {'isSuccess': false}),
      login('4', '2026-12-24T16:00:00Z'),
    ];
    List<Object?> ids(LoginFilter filter) => [
      for (final log in logs.where(filter.keeps)) log['id'],
    ];
    final day = DateTime(2026, 12, 24);
    expect(ids(LoginFilter(from: day, to: day)), ['2', '3']);
    expect(ids(LoginFilter(from: day, failed: true)), ['3']);
    expect(ids(const LoginFilter(email: 'x@y.com')), isEmpty);
    expect(LoginFilter(from: day, to: day, failed: true).count, 2);
  });

  test('沒有識別碼的舊紀錄不能刪，匯出時別人填的公式不會執行', () {
    expect(
      [
        login('ts:123', '2026-12-24'),
        login('', '2026-12-24'),
        login('ok', '2026-12-24'),
      ].map(canDeleteLogin),
      [false, false, true],
    );
    final csv = loginsCsv([
      login('1', '2026-12-24', {
        'displayName': '=HYPERLINK("x")',
        'device': 'A "B"',
      }),
    ], (_) => '2026/12/24 08:00:00');
    expect(
      csv.split('\n')[1],
      '"2026/12/24 08:00:00","1.1.1.1","TW","google","A ""B""","true",'
      '"a@b.com","\'=HYPERLINK(""x"")"',
    );
  });

  test('登入失敗的原因寫白話，不露出伺服器的代號', () {
    // server/internal/oauthlogin 和 login 會記下的代號。
    for (final code in [
      'account_disabled',
      'credential_not_found',
      'verification_failed',
      'turnstile_failed',
      'email_unverified',
      'google_account_mismatch',
      'other_account',
      'integrity_failed',
    ]) {
      expect(loginReasonWords(code), isNot(code), reason: code);
    }
  });

  test('篩選的人依信箱排，後面寫名稱', () {
    expect(
      loginPeople([
        login('1', '2026-12-24', {'email': 'z@b.com', 'displayName': ''}),
        login('2', '2026-12-24'),
        login('3', '2026-12-24', {'email': ''}),
      ]),
      [('a@b.com', 'a@b.com（王）'), ('z@b.com', 'z@b.com')],
    );
  });

  test('操作紀錄的日期換成帳本時區那一天的開頭與結尾', () {
    final day = DateTime(2026, 12, 24);
    expect(
      AuditFilter(
        from: day,
        to: day,
        result: 'failed',
        group: 'purge',
        user: 'u1',
      ).params,
      {
        'user_id': 'u1',
        'action':
            'admin.audit.purge,admin.login_audit.delete,'
            'admin.login_audit.batch_delete',
        'result': 'failed',
        'start': '2026-12-23T16:00:00.000Z',
        'end': '2026-12-24T15:59:59.999Z',
      },
    );
    expect(const AuditFilter().params, isEmpty);
  });

  test('細節欄位看得懂物件、文字與壞掉的內容，沒有內容的不列', () {
    expect(auditDetails('{"rows":0,"a":"","b":null,"self":false}'), [
      ('rows', 0),
      ('self', false),
    ]);
    expect(auditDetails('{壞'), isEmpty);
    expect(auditDetails(null), isEmpty);
    expect(metaKey('retentionDays'), 'retention_days');
    expect(auditValue('self', false), '不是');
    expect(auditValue('new_role', 'super'), '超級管理員');
    expect(auditValue('changed_fields', 'publicRegistration, x'), '開放註冊、x');
    expect(auditValue('scope', {'a': 1}), '{"a":1}');
  });

  test('輪替設定：沒改的照舊，沒確認過備份就不能打開，新打開的要再問一次', () {
    final saved = status();
    expect(KeyForm(saved, const KeyDraft()).body, {
      'expectedInstanceCount': 2,
      'backupConfirmed': false,
      'schedules': [
        {'purpose': 'jwt', 'enabled': true, 'intervalDays': 60},
        {'purpose': 'api-token', 'enabled': false, 'intervalDays': 365},
        {'purpose': 'photo', 'enabled': false, 'intervalDays': 365},
      ],
    });
    final photo = const KeyDraft().plan('photo', enabled: true);
    expect(KeyForm(saved, photo).needsBackup, isTrue);
    expect(KeyForm(saved, photo.edit(backup: true)).needsBackup, isFalse);
    expect(
      KeyForm(status({'backupConfirmedAt': 1}), photo).needsBackup,
      isFalse,
    );
    expect(KeyForm(saved, photo).newlyOn, ['photo']);
    expect(
      ['0', '3651', '1.5', '', '30'].map(
        (days) => KeyForm(
          saved,
          const KeyDraft().plan('jwt', days: days),
        ).wrongDays('jwt'),
      ),
      [true, true, true, true, false],
    );
    expect(
      ['0', '101', 'x', '100'].map(
        (count) => KeyForm(saved, KeyDraft(instances: count)).wrongInstances,
      ),
      [true, true, true, false],
    );
  });

  test('輪替停在哪一步：等副本回報、重新加密、還沒開始就停下來', () {
    int step(String status, num scanned, num done, bool ready) => keyStep({
      'status': status,
      'scanned': scanned,
      'reencrypted': done,
    }, ready: ready);
    expect(step('prepared', 0, 0, false), 1);
    expect(step('running', 10, 4, true), 2);
    expect(step('paused', 0, 0, false), 1);
    expect(step('paused', 10, 4, false), 2);
  });
}
