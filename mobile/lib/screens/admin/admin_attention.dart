import 'dart:math' as math;

import '../../l10n.dart';

/// 後台有哪些事要處理。規則和網頁的 `admin/overview/attention.ts` 相同，
/// 兩邊用同一組情況測試。

typedef Json = Map<String, dynamic>;

/// 讀到的內容，格式就是伺服器的回應。null 是還沒讀到或讀取失敗。
class AdminSnapshot {
  const AdminSnapshot({
    this.settings,
    this.email,
    this.push,
    this.time,
    this.clockGap = 0,
    this.slack = 0,
    this.logins,
    this.keys,
    this.certs,
    this.schedules,
    this.mega,
    this.restic,
    this.lastBackup,
  });

  final Json? settings, email, push, time, keys, certs, mega, lastBackup;

  /// 自動備份的狀態，只有超級管理員讀得到。
  final Json? restic;
  final List<Json>? logins, schedules;

  /// 伺服器時間減這台裝置的時間（毫秒），[slack] 是網路來回造成的誤差。
  final num clockGap, slack;
}

/// bad 和 warn 要處理；setup 是還沒設定的服務，busy 是正在進行、不用處理的事。
enum AdminTone { bad, warn, setup, busy }

/// 後台的每一區，順序和網頁相同。
enum AdminSection {
  users('users'),
  signup('signup'),
  logins('logins'),
  email('email'),
  push('push'),
  reports('reports'),
  stocks('stocks'),
  ai('ai'),
  backup('backup'),
  photos('photos'),
  audit('audit'),
  keys('keys'),
  certs('certs'),
  time('time');

  const AdminSection(this.id);

  /// 網頁 `?tab=` 的值。
  final String id;
}

class AdminTodo {
  const AdminTodo(
    this.id,
    this.tone,
    this.section, {
    this.vars = const {},
    this.at,
    this.gap,
    this.purpose,
  });

  final String id;
  final AdminTone tone;
  final AdminSection section;
  final Map<String, Object?> vars;

  /// 要換成時間文字、間隔文字、用途名稱的變數。
  final num? at, gap;
  final String? purpose;
}

const adminPurposes = ['jwt', 'api-token', 'photo'];
const clockLimit = 60000;
const offsetLimit = 5000;
const failedLoginLimit = 5;
const _manualBackupDays = 30;
const _certDays = 30;
const _hour = 3600000;
const _day = 24 * _hour;

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// 憑證的到期日寫成 `Mar 25 00:00:00 2027 GMT`。
DateTime? _certDate(String text) {
  final m = RegExp(r'^([A-Z][a-z]{2})\s+(\d+) (\d+):(\d+):(\d+) (\d{4}) GMT$')
      .firstMatch(text);
  final month = m == null ? 0 : _months.indexOf(m[1]!) + 1;
  if (m == null || month == 0) return null;
  int part(int group) => int.parse(m[group]!);
  return DateTime.utc(part(6), month, part(2), part(3), part(4), part(5));
}

/// 伺服器給的時間有毫秒、數字文字、ISO 和憑證的寫法。看不懂時是 0。
num adminMs(Object? value) => switch (value) {
  final num ms => ms,
  final String text when text.isNotEmpty =>
    num.tryParse(text) ??
        (DateTime.tryParse(text) ?? _certDate(text))?.millisecondsSinceEpoch ??
        0,
  _ => 0,
};

List<Json> adminRows(Object? value) => [
  if (value is List)
    for (final row in value)
      if (row is Map) row.cast<String, dynamic>(),
];

Json? _map(Object? value) => value is Map ? value.cast() : null;

/// 過去一天的登入失敗，以及失敗最多的來源位址。
({int count, String ip, int most}) failedLogins(List<Json> logins, num now) {
  final recent = [
    for (final login in logins)
      if (login['isSuccess'] == false && now - adminMs(login['loginAt']) < _day)
        login,
  ];
  final counts = <String, int>{};
  for (final login in recent) {
    final ip = '${login['ipAddress'] ?? ''}';
    counts[ip] = (counts[ip] ?? 0) + 1;
  }
  final top = counts.entries.fold<MapEntry<String, int>?>(
    null,
    (best, entry) => best == null || entry.value > best.value ? entry : best,
  );
  return (count: recent.length, ip: top?.key ?? '', most: top?.value ?? 0);
}

/// 還沒做完的輪替。同一種用途同時只會有一個。
Json? activeRotation(Json keys, String purpose) => adminRows(keys['rotations'])
    .where(
      (item) =>
          item['purpose'] == purpose &&
          const ['prepared', 'running', 'paused'].contains(item['status']),
    )
    .firstOrNull;

/// 最近一次確定做完的整站備份，包含自動備份和自己下載、上傳的。沒有紀錄時是 0。
num lastBackupAt(AdminSnapshot all) => math.max(
  adminMs(_map(all.restic?['lastSuccess'])?['finishedAt']),
  adminMs(adminRows(all.lastBackup?['data']).firstOrNull?['timestamp']),
);

List<AdminTodo> _backup(AdminSnapshot all, num now) {
  const section = AdminSection.backup;
  final restic = all.restic;
  final run = _map(restic?['lastRun']);
  final out = [
    if (run?['status'] == 'failed')
      AdminTodo(
        'backupFailed',
        AdminTone.bad,
        section,
        at: adminMs(run!['finishedAt'] ?? run['requestedAt']),
      ),
  ];
  // 一般管理員看不到自動備份的狀態，沒有手動紀錄時不能說沒有備份過。
  if (all.lastBackup == null || restic == null) return out;
  final at = lastBackupAt(all);
  final settings = _map(restic['settings']);
  final configured = restic['configured'] == true;
  if (configured && settings?['enabled'] == true) {
    // 沒有失敗，卻超過三輪都沒有新的快照，多半是伺服器停過或排程沒有跑。
    final hours = settings?['intervalHours'] as num? ?? 0;
    final limit = math.max<num>(hours * 3, 26) * _hour;
    if (out.isNotEmpty) return out;
    if (at > 0 && now - at > limit) {
      return [AdminTodo('backupStale', AdminTone.warn, section, at: at)];
    }
    final waiting = const ['queued', 'running'].contains(run?['status']);
    return [
      if (at == 0 && !waiting)
        const AdminTodo('backupNone', AdminTone.warn, section),
    ];
  }
  if (at == 0) {
    final place = configured || all.mega?['configured'] == true;
    out.add(
      AdminTodo(place ? 'backupNone' : 'backupUnset', AdminTone.warn, section),
    );
  } else if (now - at > _manualBackupDays * _day) {
    out.add(
      AdminTodo(
        'backupOld',
        AdminTone.warn,
        section,
        at: at,
        vars: {'days': (now - at) ~/ _day},
      ),
    );
  }
  return out;
}

List<AdminTodo> _keys(Json? status) {
  const section = AdminSection.keys;
  if (status == null) return const [];
  if ('${status['keyringErrorCode'] ?? ''}'.isNotEmpty) {
    return const [AdminTodo('keysBroken', AdminTone.bad, section)];
  }
  final out = <AdminTodo>[];
  for (final purpose in adminPurposes) {
    final rotation = activeRotation(status, purpose);
    final schedule = adminRows(status['schedules'])
        .where((item) => item['purpose'] == purpose)
        .firstOrNull;
    // 管理員自己暫停、而且沒有做到一半的，不算有事。
    final failed = [rotation, schedule].any((item) {
      final code = '${item?['lastErrorCode'] ?? ''}';
      return code.isNotEmpty && code != 'ADMIN_PAUSED';
    });
    if (failed) {
      out.add(
        AdminTodo('keysFailed', AdminTone.bad, section, purpose: purpose),
      );
    } else if (rotation?['status'] == 'paused') {
      out.add(
        AdminTodo('keysPaused', AdminTone.warn, section, purpose: purpose),
      );
    } else if (rotation != null) {
      out.add(
        AdminTodo('keysRunning', AdminTone.busy, section, purpose: purpose),
      );
    }
  }
  return out;
}

List<AdminTodo> _certs(Json? all, num now) {
  const section = AdminSection.certs;
  final out = <AdminTodo>[];
  for (final name in ['originCert', 'originCa']) {
    final cert = _map(all?[name]);
    if (cert == null) continue;
    if ('${cert['error'] ?? ''}'.isNotEmpty) {
      out.add(const AdminTodo('certBroken', AdminTone.bad, section));
      continue;
    }
    final until = adminMs(cert['validTo']);
    if (until == 0 || until - now > _certDays * _day) continue;
    out.add(
      until <= now
          ? AdminTodo('certExpired', AdminTone.bad, section, at: until)
          : AdminTodo('certSoon', AdminTone.warn, section, at: until),
    );
  }
  return out;
}

/// 有哪些事要處理，嚴重的在前面。只看讀到的部分，沒讀到的由畫面另外說明，
/// 不能當成沒事。
List<AdminTodo> adminTodos(AdminSnapshot all, num now) {
  final out = [
    ..._backup(all, now),
    ..._keys(all.keys),
    ..._certs(all.certs, now),
  ];
  if (all.time case final time?) {
    final offset = (time['offsetMs'] as num? ?? 0).abs();
    if (all.clockGap.abs() - all.slack > clockLimit) {
      out.add(
        AdminTodo(
          all.clockGap > 0 ? 'clockAhead' : 'clockBehind',
          AdminTone.warn,
          AdminSection.time,
          gap: all.clockGap.abs(),
        ),
      );
    } else if (offset >= offsetLimit) {
      out.add(
        AdminTodo(
          'clockOffset',
          AdminTone.warn,
          AdminSection.time,
          gap: offset,
        ),
      );
    }
  }
  final email = all.email;
  final mail =
      '${email?['primary'] ?? ''}${email?['fallback'] ?? ''}'.isNotEmpty;
  final sending = [
    for (final item in all.schedules ?? const <Json>[])
      if (item['enabled'] == true && item['notifyEmail'] == true) item,
  ];
  if (email != null && !mail) {
    out.add(
      sending.isEmpty
          ? const AdminTodo('mailUnset', AdminTone.setup, AdminSection.email)
          : AdminTodo(
              'mailNeeded',
              AdminTone.bad,
              AdminSection.email,
              vars: {'count': sending.length},
            ),
    );
  }
  final failing = sending
      .where(
        (item) =>
            RegExp('錯誤：|寄送失敗|更新失敗').hasMatch('${item['lastSummary'] ?? ''}'),
      )
      .length;
  if (failing > 0 && mail) {
    out.add(
      AdminTodo(
        'reportsFailed',
        AdminTone.warn,
        AdminSection.reports,
        vars: {'count': failing},
      ),
    );
  }
  if (all.push != null && all.push!['enabled'] != true) {
    out.add(const AdminTodo('pushUnset', AdminTone.setup, AdminSection.push));
  }
  final settings = all.settings;
  if (settings?['stockAutoUpdateEnabled'] == true &&
      '${settings!['stockAutoUpdateLastSummary'] ?? ''}'.contains('更新失敗')) {
    out.add(
      AdminTodo(
        'stocksFailed',
        AdminTone.warn,
        AdminSection.stocks,
        at: adminMs(settings['stockAutoUpdateLastRun']),
      ),
    );
  }
  if (all.logins case final logins?) {
    final (:count, :ip, :most) = failedLogins(logins, now);
    if (count >= failedLoginLimit) {
      out.add(
        AdminTodo(
          'loginsFailed',
          AdminTone.warn,
          AdminSection.logins,
          vars: {'count': count, 'ip': ip, 'most': most},
        ),
      );
    }
  }
  // 同一種輕重維持原本的順序。
  return [
    for (final tone in AdminTone.values)
      for (final item in out)
        if (item.tone == tone) item,
  ];
}

/// 差多久：不到 1 秒、12 秒、3 分鐘、5 小時、2 天。
String spanWords(num ms) {
  final seconds = ms.abs() / 1000;
  return seconds < 1
      ? trKey('uiAdminTimeNone')
      : seconds < 60
      ? trKey('uiAdminTimeSeconds', {'count': seconds.round()})
      : seconds < 3600
      ? trKey('uiAdminTimeMinutes', {'count': (seconds / 60).round()})
      : seconds < 172800
      ? trKey('uiAdminTimeHours', {'count': (seconds / 3600).round()})
      : trKey('uiAdminTimeDays', {'count': (seconds / 86400).round()});
}

String purposeWords(String purpose) => switch (purpose) {
  'jwt' => trKey('uiAdminKeysPurposeJwt'),
  'photo' => trKey('uiAdminKeysPurposePhoto'),
  _ => trKey('uiAdminKeysPurposeApiToken'),
};
