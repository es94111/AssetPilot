import '../../api_client.dart';
import '../../l10n.dart';
import '../plan/plan_source.dart' show planOffline;
import '../settings/settings_feed.dart';
import '../settings/settings_words.dart';
import 'admin_attention.dart';
import 'admin_words.dart';

/// 後台首頁的每一格各自讀取，一格失敗不影響其他格。
class AdminFeeds {
  AdminFeeds({required this.canWrite});

  /// 超級管理員。一般管理員讀自動備份會被拒絕，不要送出。
  final bool canWrite;
  final _api = ApiClient.instance;

  Feed<Json> _map(String path) =>
      Feed(() async => (await _api.adminStatus(path) as Map).cast());

  late final settings = Feed(_api.adminSystemSettings);
  late final users = Feed(() async => adminRows(await _api.adminUsers()));
  late final logins = Feed(() async => adminRows(await _api.adminLoginAudit()));
  late final time = Feed(_api.adminServerTime);
  late final email = _map('email-providers');
  late final push = _map('/api/push/public-key');
  late final schedules = Feed(
    () async => adminRows(await _api.adminStatus('report-schedules')),
  );
  late final keys = _map('keyring-rotation');
  late final certs = _map('certs');
  late final mega = _map('/api/database/mega-s4');
  late final restic = _map('/api/database/restic');

  /// 最近一次有人下載整站備份或上傳到 MEGA S4。
  late final lastBackup = _map(
    'data-audit?action=download_backup,mega_s4_backup&result=success&pageSize=1',
  );
  late final ai = _map('notification-ai');
  late final photos = _map('/api/transactions/attachments/storage');
  late final retention = _map('data-audit/retention');

  /// 用來判斷有沒有事的那幾份。
  List<Feed<Object?>> get checks => [
    settings,
    email,
    push,
    time,
    schedules,
    logins,
    keys,
    certs,
    mega,
    lastBackup,
    if (canWrite) restic,
  ];

  List<Feed<Object?>> get all => [...checks, users, ai, photos, retention];

  /// 管理員的來源位址沒有在名單裡時，每一區都會被拒絕，說一次就好。
  bool get refused => settings.data == null && _status(settings.error) == 403;

  static int _status(Object? error) =>
      error is ApiException ? error.statusCode : 0;

  bool get waiting => checks.any((feed) => feed.waiting);
  bool get refreshing => all.any((feed) => feed.loading);
  int get failed => checks.where((feed) => feed.error != null).length;
  bool get offline =>
      checks.any((feed) => feed.error != null && planOffline(feed.error));

  /// 最近一次讀到內容的時間，判斷「過去一天」「多久沒備份」用。
  DateTime get now => checks
      .map((feed) => feed.savedAt)
      .nonNulls
      .fold(
        DateTime.fromMillisecondsSinceEpoch(0),
        (last, at) => at.isAfter(last) ? at : last,
      );

  AdminSnapshot get snapshot {
    // 伺服器回答的那一刻，大約在送出和收到的中間。
    final asked = time.askedAt?.millisecondsSinceEpoch ?? 0;
    final saved = time.savedAt?.millisecondsSinceEpoch ?? 0;
    return AdminSnapshot(
      settings: settings.data,
      email: email.data,
      push: push.data,
      time: time.data,
      clockGap: time.data == null
          ? 0
          : adminMs(time.data!['realNow']) - (asked + saved) / 2,
      slack: (saved - asked) / 2,
      logins: logins.data,
      keys: keys.data,
      certs: certs.data,
      schedules: schedules.data,
      mega: mega.data,
      restic: canWrite ? restic.data : null,
      lastBackup: lastBackup.data,
    );
  }

  void dispose() {
    for (final feed in {...all, restic}) {
      feed.dispose();
    }
  }

  /// 每一區目前的值。還在讀是 null，讀不到時說讀不到。
  String? value(AdminSection section) {
    String? of(Feed<Json> feed, String Function(Json data) words) =>
        feed.data == null ? _missing(feed) : words(feed.data!);
    String? list(Feed<List<Json>> feed, String Function(List<Json>) words) =>
        feed.data == null ? _missing(feed) : words(feed.data!);
    switch (section) {
      case AdminSection.users:
        return list(
          users,
          (rows) => trKey('uiAdminValueUsers', {
            'count': rows.length,
            'admins': rows.where((u) => adminRoleOf(u) != 'user').length,
          }),
        );
      case AdminSection.signup:
        return of(settings, (data) {
          final allowed = data['allowedRegistrationEmails'] as List? ?? [];
          return allowed.isNotEmpty
              ? trKey('uiAdminValueSignupList', {'count': allowed.length})
              : trKey(
                  data['publicRegistration'] == true
                      ? 'uiAdminValueSignupOpen'
                      : 'uiAdminValueSignupClosed',
                );
        });
      case AdminSection.logins:
        return list(logins, (rows) {
          final count = failedLogins(rows, now.millisecondsSinceEpoch).count;
          return count > 0
              ? trKey('uiAdminValueLogins', {'count': count})
              : trKey('uiAdminValueLoginsNone');
        });
      case AdminSection.email:
        return of(email, (data) {
          final names = [
            for (final key in ['primary', 'fallback'])
              if ('${data[key] ?? ''}'.isNotEmpty)
                switch (data[key]) {
                  'smtp' => 'SMTP',
                  'resend' => 'Resend',
                  final other => '$other',
                },
          ];
          return names.isEmpty ? trKey('uiAdminValueUnset') : names.join('、');
        });
      case AdminSection.push:
        return of(
          push,
          (data) => trKey(
            data['enabled'] == true
                ? 'uiAdminValuePushOn'
                : 'uiAdminValuePushOff',
          ),
        );
      case AdminSection.reports:
        return list(
          schedules,
          (rows) => rows.isEmpty
              ? trKey('uiAdminValueReportsNone')
              : trKey('uiAdminValueReports', {
                  'count': rows.length,
                  'on': rows.where((r) => r['enabled'] == true).length,
                }),
        );
      case AdminSection.stocks:
        return of(
          settings,
          (data) => data['stockAutoUpdateEnabled'] == true
              ? trKey('uiAdminValueStocks', {
                  'minutes': data['stockAutoUpdateIntervalMin'],
                })
              : trKey('uiAdminValueOff'),
        );
      case AdminSection.ai:
        return of(
          ai,
          (data) => trKey(
            data['enabled'] == true
                ? 'uiAdminValueAiOn'
                : data['hasApiKey'] == true
                ? 'uiAdminValueAiOff'
                : 'uiAdminValueUnset',
          ),
        );
      case AdminSection.photos:
        if (settings.data == null) return _missing(settings);
        return of(photos, (data) {
          final cloud =
              settings.data!['transactionPhotoStorage'] == 's3' &&
              (data['s3'] as Map?)?['configured'] == true;
          return [
            trKey(cloud ? 'uiAdminValuePhotosCloud' : 'uiAdminValuePhotosHere'),
            trKey(
              data['encryptionEnabled'] == true
                  ? 'uiAdminValuePhotosLocked'
                  : 'uiAdminValuePhotosOpen',
            ),
          ].join('、');
        });
      case AdminSection.backup:
        final at = lastBackupAt(snapshot);
        if (at > 0) return whenWords(at);
        return of(
          lastBackup,
          (_) => trKey(
            canWrite && restic.data != null
                ? 'uiAdminValueBackupNone'
                : 'uiAdminValueBackupManualNone',
          ),
        );
      case AdminSection.audit:
        return of(
          retention,
          (data) => data['retention_days'] == 'forever'
              ? trKey('uiAdminValueAuditForever')
              : trKey('uiAdminValueAudit', {'days': data['retention_days']}),
        );
      case AdminSection.keys:
        return of(keys, _keysValue);
      case AdminSection.certs:
        return of(certs, (data) {
          final cert = data['originCert'] as Map?;
          return cert == null
              ? trKey('uiAdminValueCertsNone')
              : '${cert['error'] ?? ''}'.isNotEmpty
              ? trKey('uiAdminValueCertsBroken')
              : trKey('uiAdminValueCerts', {
                  'date': dateOnlyWords(adminMs(cert['validTo'])),
                });
        });
      case AdminSection.time:
        return of(time, (_) {
          final AdminSnapshot(:clockGap, :slack) = snapshot;
          return clockGap.abs() - slack < 1000
              ? trKey('uiAdminValueTimeFine')
              : trKey('uiAdminValueTimeGap', {'gap': spanWords(clockGap)});
        });
    }
  }

  static String? _missing(Feed<Object?> feed) =>
      feed.error == null ? null : trKey('uiAdminValueUnread');

  static String _keysValue(Json data) {
    if ('${data['keyringErrorCode'] ?? ''}'.isNotEmpty) {
      return trKey('uiAdminValueKeysBroken');
    }
    if (data['keyringEnabled'] != true) return trKey('uiAdminValueKeysOff');
    if (adminPurposes.any((p) => activeRotation(data, p) != null)) {
      return trKey('uiAdminValueKeysRunning');
    }
    final on = adminRows(data['schedules'])
        .where((s) => s['enabled'] == true && s['paused'] != true)
        .length;
    return on > 0
        ? trKey('uiAdminValueKeysAuto', {'count': on})
        : trKey('uiAdminValueKeysManual');
  }
}
