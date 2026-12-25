// 後台首頁「有沒有事要處理」的判斷，情況和網頁的 tests/lib/adminAttention.test.ts 相同。
import 'package:assetpilot/screens/admin/admin_attention.dart';
import 'package:assetpilot/screens/admin/signup_rules.dart';
import 'package:assetpilot/screens/admin/stocks_section.dart' show summaryBody;
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 25, 4).millisecondsSinceEpoch;
const hour = 3600000;
const day = 24 * hour;

Json run(String status, num hoursAgo) => {
  'status': status,
  'requestedAt': now - hoursAgo * hour,
  'finishedAt': status == 'running' ? null : now - hoursAgo * hour,
};

Json restic([Json extra = const {}]) => {
  'configured': true,
  'settings': {'enabled': true, 'intervalHours': 6},
  'lastRun': run('success', 3),
  'lastSuccess': run('success', 3),
  ...extra,
};

Json audit([num? daysAgo]) => {
  'data': [
    if (daysAgo != null)
      {
        'action': 'download_backup',
        'timestamp': DateTime.fromMillisecondsSinceEpoch(
          (now - daysAgo * day).toInt(),
          isUtc: true,
        ).toIso8601String(),
      },
  ],
};

Json keys([Json extra = const {}]) => {
  'keyringEnabled': true,
  'keyringErrorCode': '',
  'schedules': <Object>[],
  'rotations': <Object>[],
  ...extra,
};

const mail = {'primary': 'smtp', 'fallback': ''};
const noMail = {'primary': '', 'fallback': ''};
const noCerts = {
  'originCert': null,
  'originKeyExists': false,
  'originCa': null,
};
final settings = {
  'stockAutoUpdateEnabled': true,
  'stockAutoUpdateLastRun': now,
  'stockAutoUpdateLastSummary': '2026-12-24T05:30:00Z 排程：更新 3/3 檔（3 筆持股）',
};

List<AdminTodo> todos({
  Json? restic_,
  bool noRestic = false,
  Json email = mail,
  bool push = true,
  num gap = 120,
  num slack = 80,
  num offset = 0,
  List<Json> logins = const [],
  Json? keyring,
  Json certs = noCerts,
  List<Json> schedules = const [],
  bool mega = true,
  Json? lastBackup,
}) => adminTodos(
  AdminSnapshot(
    settings: settings,
    email: email,
    push: {'enabled': push},
    time: {'realNow': now, 'offsetMs': offset},
    clockGap: gap,
    slack: slack,
    logins: logins,
    keys: keyring ?? keys(),
    certs: certs,
    schedules: schedules,
    mega: {'configured': mega},
    restic: noRestic ? null : restic_ ?? restic(),
    lastBackup: lastBackup ?? audit(),
  ),
  now,
);

List<String> ids(List<AdminTodo> items) => [for (final item in items) item.id];

void main() {
  test('沒有事、還沒讀到，都不會亂說', () {
    expect(todos(), isEmpty);
    expect(adminTodos(const AdminSnapshot(), now), isEmpty);
  });

  test('備份：失敗、停了、從來沒有、太久沒做，各講各的', () {
    expect(ids(todos(restic_: restic({'lastRun': run('failed', 1)}))), [
      'backupFailed',
    ]);
    expect(
      ids(
        todos(
          restic_: restic({
            'lastRun': run('success', 40),
            'lastSuccess': run('success', 40),
          }),
        ),
      ),
      ['backupStale'],
    );
    expect(
      ids(todos(restic_: restic({'lastRun': null, 'lastSuccess': null}))),
      ['backupNone'],
    );
    expect(
      todos(
        restic_: restic({'lastRun': run('running', 0), 'lastSuccess': null}),
      ),
      isEmpty,
      reason: '第一次正在備份，不用提醒',
    );
    final off = restic({
      'configured': false,
      'lastRun': null,
      'lastSuccess': null,
    });
    expect(ids(todos(restic_: off, mega: false)), ['backupUnset']);
    expect(todos(restic_: off, lastBackup: audit(29)), isEmpty);
    expect(ids(todos(restic_: off, lastBackup: audit(41))), ['backupOld']);
    expect(
      lastBackupAt(AdminSnapshot(restic: restic(), lastBackup: audit(0))),
      now,
    );
    expect(todos(noRestic: true), isEmpty, reason: '讀不到自動備份，不能說沒有備份過');
  });

  test('報表寄不出去比單純沒設定寄信嚴重', () {
    const schedule = {'enabled': true, 'notifyEmail': true, 'lastSummary': ''};
    expect(ids(todos(email: noMail)), ['mailUnset']);
    final needed = todos(email: noMail, schedules: [schedule]).single;
    expect((needed.id, needed.tone), ('mailNeeded', AdminTone.bad));
    expect(
      ids(
        todos(
          email: noMail,
          schedules: [
            {...schedule, 'enabled': false},
          ],
        ),
      ),
      ['mailUnset'],
    );
    expect(todos(email: {'primary': '', 'fallback': 'resend'}), isEmpty);
    expect(
      ids(
        todos(
          schedules: [
            {
              ...schedule,
              'lastSummary':
                  '2026-12-20T13:30:00Z 使用者操作：Email 寄送失敗 | 錯誤：timeout',
            },
          ],
        ),
      ),
      ['reportsFailed'],
    );
  });

  test('時間：網路慢造成的誤差不算，伺服器自己量過的偏差要算', () {
    expect(todos(gap: clockLimit + 50, slack: 100), isEmpty);
    expect(ids(todos(gap: 180000)), ['clockAhead']);
    expect(ids(todos(gap: -180000)), ['clockBehind']);
    expect(ids(todos(offset: -9000)), ['clockOffset']);
  });

  test('金鑰：出錯、停在一半、正在進行分得開', () {
    const schedule = {
      'purpose': 'jwt',
      'enabled': true,
      'paused': true,
      'lastErrorCode': 'ADMIN_PAUSED',
    };
    const rotation = {
      'purpose': 'jwt',
      'status': 'running',
      'lastErrorCode': '',
    };
    List<AdminTodo> of(Json extra) => todos(keyring: keys(extra));
    expect(
      of({
        'schedules': [schedule],
      }),
      isEmpty,
    );
    expect(
      ids(
        of({
          'schedules': [schedule],
          'rotations': [
            {...rotation, 'status': 'paused'},
          ],
        }),
      ),
      ['keysPaused'],
    );
    expect(
      of({
        'rotations': [rotation],
      }).single.tone,
      AdminTone.busy,
    );
    expect(
      ids(
        of({
          'rotations': [
            {
              ...rotation,
              'status': 'paused',
              'lastErrorCode': 'ROTATION_BATCH_FAILED',
            },
          ],
        }),
      ),
      ['keysFailed'],
    );
    expect(
      of({
        'rotations': [
          {...rotation, 'status': 'completed'},
        ],
      }),
      isEmpty,
    );
    expect(
      ids(
        of({
          'keyringEnabled': false,
          'keyringErrorCode': 'KEYRING_CHECK_FAILED',
        }),
      ),
      ['keysBroken'],
    );
    expect(of({'keyringEnabled': false}), isEmpty, reason: '沒有啟用是正常的選擇');
  });

  test('憑證快到期、過期、讀不懂', () {
    Json cert(String? validTo, [String? error]) => {
      'originCert': {'validTo': ?validTo, 'error': ?error},
      'originKeyExists': true,
      'originCa': null,
    };
    expect(todos(certs: cert('Mar 25 00:00:00 2027 GMT')), isEmpty);
    expect(ids(todos(certs: cert('Jan  5 00:00:00 2027 GMT'))), ['certSoon']);
    expect(ids(todos(certs: cert('Dec 20 00:00:00 2026 GMT'))), [
      'certExpired',
    ]);
    expect(ids(todos(certs: cert(null, '憑證格式錯誤'))), ['certBroken']);
  });

  test('登入失敗只算過去一天，並找出最多的來源', () {
    Json log(num hoursAgo, String ip, [bool ok = false]) => {
      'loginAt': now - hoursAgo * hour,
      'ipAddress': ip,
      'isSuccess': ok,
    };
    final logins = [
      log(1, 'a'),
      log(2, 'b'),
      log(3, 'b'),
      log(4, 'b'),
      log(5, 'a', true),
      log(30, 'a'),
      log(31, 'a'),
    ];
    expect(failedLogins(logins, now), (count: 4, ip: 'b', most: 3));
    expect(todos(logins: logins), isEmpty);
    expect(ids(todos(logins: [...logins, log(6, 'c')])), ['loginsFailed']);
  });

  test('嚴重的排前面，還沒設定的在後面', () {
    expect(
      ids(
        todos(
          push: false,
          restic_: restic({'lastRun': run('failed', 1)}),
          offset: 9000,
        ),
      ),
      ['backupFailed', 'clockOffset', 'pushUnset'],
    );
  });

  test('註冊名單與網路位址的寫法和網頁相同', () {
    expect(parseList('A@example.com, *@example.org\n a@example.com'), [
      'a@example.com',
      '*@example.org',
    ]);
    expect(wrongEmails(['a@b.co', '*@example.org', '亂寫', '*@x']), [
      '亂寫',
      '*@x',
    ]);
    expect(
      wrongIps(['203.0.113.5', '2001:db8::1', '10.0.0.0/8', '256.1.1.1']),
      ['10.0.0.0/8', '256.1.1.1'],
    );
    expect(locksOut([], '1.1.1.1'), isFalse);
    expect(locksOut(['1.1.1.1'], '1.1.1.1'), isFalse);
    expect(locksOut(['1.1.1.1'], ''), isTrue);
    expect(
      summaryBody(
        '2026-12-24T05:30:00Z 排程：更新 12/12 檔（30 筆持股）'
        '（完成於 2026-12-24T05:30:04Z）',
      ),
      '排程：更新 12/12 檔（30 筆持股）',
    );
  });
}
