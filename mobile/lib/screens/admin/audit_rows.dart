import 'dart:convert';

import '../../ledger_clock.dart';

/// 操作紀錄的篩選條件。日期是帳本時區的整天。
class AuditFilter {
  const AuditFilter({
    this.user = '',
    this.group = '',
    this.result = '',
    this.from,
    this.to,
  });

  final String user, group, result;
  final DateTime? from, to;

  /// 用了幾個條件，兩個日期算一個。
  int get count => [
    user.isNotEmpty,
    group.isNotEmpty,
    result.isNotEmpty,
    from != null || to != null,
  ].where((on) => on).length;

  /// 伺服器比對的是世界標準時間的文字，日期要換成那一天的開頭與結尾。
  Map<String, String> get params => {
    if (user.isNotEmpty) 'user_id': user,
    if (auditGroups[group] case final actions?) 'action': actions.join(','),
    if (result.isNotEmpty) 'result': result,
    if (from case final from?) 'start': dayStart(from).toIso8601String(),
    if (to case final to?)
      'end': dayStart(DateTime(to.year, to.month, to.day + 1))
          .subtract(const Duration(milliseconds: 1))
          .toIso8601String(),
  };
}

/// 常要找的幾類動作，和網頁相同。其他動作在「全部動作」裡看得到。
const auditGroups = {
  'people': [
    'admin.user.create',
    'admin.user.role_change',
    'admin.user.delete',
    'account.self_delete',
    'recovery_session_start',
    'recovery_complete',
  ],
  'settings': [
    'admin.system_settings.update',
    'admin.notification_ai.update',
    'admin.server_time.update',
    'admin.audit.retention_update',
    'mega_s4_config_update',
    'restic_backup_settings_update',
  ],
  'backup': [
    'download_backup',
    'restore_backup',
    'restore_failed',
    'mega_s4_backup',
    'restic_backup_requested',
    'export_data_bundle',
    'restore_data_bundle',
  ],
  'security': [
    'admin.keyring_rotation.settings_update',
    'admin.keyring_rotation.pause',
    'admin.keyring_rotation.resume',
    'keyring.rotation.completed',
    'keyring.rotation.paused',
    'admin.cert.deploy',
    'admin.cert.delete',
    'api_token_create',
    'api_token_update',
    'api_token_revoke',
  ],
  'purge': [
    'admin.audit.purge',
    'admin.login_audit.delete',
    'admin.login_audit.batch_delete',
  ],
};

const auditResults = ['success', 'failed', 'rolled_back'];
const auditRetentions = ['30', '90', '180', '365', 'forever'];

/// 帳本時區的某一天從什麼時候開始。
DateTime dayStart(DateTime day) {
  final midnight = DateTime.utc(day.year, day.month, day.day);
  final local = LedgerClock.at(midnight);
  final shown = DateTime.utc(
    local.year,
    local.month,
    local.day,
    local.hour,
    local.minute,
  );
  return midnight.subtract(shown.difference(midnight));
}

/// 代號裡的符號都換成底線，才對得到文字。
String wordKey(String code) => code.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_');

/// 細節欄位有 retentionDays 和 retention_days 兩種寫法，當成同一個。
String metaKey(String name) => name.replaceAllMapped(
  RegExp('[A-Z]'),
  (letter) => '_${letter[0]!.toLowerCase()}',
);

/// 細節欄位，順序和伺服器相同。沒有內容的不列。
List<(String, Object)> auditDetails(Object? metadata) {
  var data = metadata;
  if (data is String) {
    try {
      data = jsonDecode(data.isEmpty ? '{}' : data);
    } on FormatException {
      return const [];
    }
  }
  return [
    if (data is Map)
      for (final MapEntry(:key, :value) in data.entries)
        if (value != null && value != '') ('$key', value as Object),
  ];
}
