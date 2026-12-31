// 後台每一支的回應，欄位照 server/internal 的 adminsystem、adminusers、servertime、backup。
import 'settings_fixture.dart';

Json adminUser(String id, String email, String? name, [String role = 'user']) =>
    {
      'id': id,
      'email': email,
      'displayName': name,
      'createdAt': '2026-0${id.length % 9 + 1}-12T03:00:00.000Z',
      'googleId': id == 'u1' ? 'g-1' : '',
      'hasPassword': false,
      'isAdmin': role != 'user',
      'adminRole': role == 'user' ? '' : role,
      'isSuperAdmin': role == 'super',
    };

Json adminLogin(int i, {bool ok = true, String reason = ''}) => {
  'id': 'la_$i',
  'loginAt': ago(Duration(minutes: 40 + i * 95)),
  'ipAddress': ok ? '203.0.113.${i % 5 + 3}' : '198.51.100.7',
  'country': ok ? 'TW' : 'RU',
  'loginMethod': i.isEven ? 'passkey' : 'google',
  'device': i.isEven ? 'macOS · Safari' : 'Windows · Chrome',
  'userAgent': '',
  'userId': ok ? 'u1' : null,
  'email': ok ? 'demo@example.com' : '',
  'displayName': ok ? '小明' : '',
  'isAdminLogin': ok,
  'isSuccess': ok,
  'failureReason': reason,
};

Json _run(String status) => {
  'id': 'r',
  'source': 'scheduled',
  'status': status,
  'requestedAt': ago(const Duration(hours: 3)),
  'finishedAt': ago(const Duration(hours: 3)),
};

/// 每一項都正常。要看某一件事時只換掉那一支。
Json adminReplies() => {
  'system-settings': <String, dynamic>{
    'publicRegistration': true,
    'invitedRegistration': 'admin',
    'allowedRegistrationEmails': <String>[],
    'adminIpAllowlist': <String>[],
    'routeAuditMode': 'security',
    'transactionPhotoStorage': null,
    'transactionPhotoMaxBytes': 20 * 1024 * 1024,
    'stockAutoUpdateEnabled': true,
    'stockAutoUpdateIntervalMin': 15,
    'stockAutoUpdateLastRun': ago(const Duration(hours: 7)),
    'stockAutoUpdateLastSummary':
        '2026-12-24T05:30:00.000Z 排程：更新 12/12 檔（30 筆持股）'
        '（完成於 2026-12-24T05:30:04.000Z）',
  },
  'users': [
    adminUser('u1', 'demo@example.com', '小明', 'super'),
    adminUser('u2', 'mei@example.com', '小美', 'readonly'),
    adminUser('u3', 'grandpa@example.com', null),
  ],
  'login-audit': {
    'scope': 'all',
    'logs': [for (var i = 0; i < 6; i++) adminLogin(i)],
  },
  'own-logins': [adminLogin(0)],
  'server-time': <String, dynamic>{
    'realNow': settingsNow.millisecondsSinceEpoch,
    'effectiveNow': settingsNow.millisecondsSinceEpoch,
    'offsetMs': 0,
    'timezone': 'Asia/Taipei',
    'timezoneOffsetMinutes': 480,
    'uptimeSeconds': 3 * 86400,
  },
  'email-providers': {
    'primary': 'resend',
    'fallback': 'smtp',
    'configured': {'smtp': true, 'resend': true},
  },
  'push': {'enabled': true, 'publicKey': 'x'},
  'report-schedules': <Json>[
    {'id': 'rs_1', 'enabled': true, 'notifyEmail': true, 'lastSummary': ''},
  ],
  'keyring-rotation': <String, dynamic>{
    'keyringEnabled': true,
    'keyringErrorCode': '',
    'schedules': [
      {'purpose': 'jwt', 'enabled': true, 'paused': false, 'lastErrorCode': ''},
    ],
    'rotations': <Object>[],
  },
  'certs': {'originCert': null, 'originKeyExists': false, 'originCa': null},
  'mega': {'configured': true, 'bucket': 'backup'},
  'restic': {
    'configured': true,
    'settings': {'enabled': true, 'intervalHours': 6},
    'lastRun': _run('success'),
    'lastSuccess': _run('success'),
  },
  'data-audit': {'data': <Object>[], 'total': 0, 'page': 1, 'totalPages': 1},
  'notification-ai': {'enabled': false, 'hasApiKey': false},
  'photos': {
    'local': <String, dynamic>{},
    's3': {'configured': true, 'bucket': 'photos'},
    'maxBytes': 20 * 1024 * 1024,
    'encryptionEnabled': true,
  },
  'data-audit/retention': {'retention_days': '90'},
};
