import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/settings_words.dart';
import 'admin_attention.dart' show Json, adminMs;
import 'admin_parts.dart';
import 'audit_rows.dart';
import 'audit_words.dart';

String _or(String words, Object? raw) => words.isNotEmpty
    ? words
    : '${raw ?? ''}'.isEmpty
    ? '—'
    : '$raw';

String auditActionName(Json log) =>
    _or(auditActions(wordKey('${log['action'] ?? ''}')), log['action']);

String auditResultName(Object? result) =>
    _or(auditWordsOfResult('${result ?? ''}'), result);

String auditGroupName(String id) => switch (id) {
  'people' => trKey('uiAdminAuditGroupsPeople'),
  'settings' => trKey('uiAdminAuditGroupsSettings'),
  'backup' => trKey('uiAdminAuditGroupsBackup'),
  'security' => trKey('uiAdminAuditGroupsSecurity'),
  _ => trKey('uiAdminAuditGroupsPurge'),
};

/// 細節欄位的值換成白話。
String auditValue(String name, Object raw) {
  if (raw is bool) return trKey(raw ? 'uiAdminYes' : 'uiAdminNo');
  if (raw is String && (name == 'old_role' || name == 'new_role')) {
    return _or(auditRoles(wordKey(raw)), raw);
  }
  if (raw is String && name == 'changed_fields') {
    return raw
        .split(RegExp(r',\s*'))
        .map((field) => _or(auditFields(wordKey(field)), field))
        .join('、');
  }
  return raw is Map || raw is List ? jsonEncode(raw) : '$raw';
}

/// 一筆紀錄的完整內容。[who] 是已經換成信箱的人。
void showAuditLog(BuildContext context, Json log, String who) {
  String or(Object? value) => '${value ?? ''}'.isEmpty ? '—' : '$value';
  apShowSheet<void>(
    context,
    title: auditActionName(log),
    builder: (context) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: ValueList([
        (trKey('uiAdminLoginsTime'), exactWords(adminMs(log['timestamp']))),
        (
          trKey('uiAdminAuditWho'),
          '$who・${_or(auditRoles(wordKey(or(log['role']))), log['role'])}',
        ),
        (trKey('uiAdminLoginsResult'), auditResultName(log['result'])),
        for (final (name, raw) in auditDetails(log['metadata']))
          (_or(auditMeta(wordKey(metaKey(name))), name), auditValue(name, raw)),
        (trKey('uiAdminLoginsIp'), or(log['ip_address'])),
        (trKey('uiAdminLoginsAgent'), or(log['user_agent'])),
      ]),
    ),
  );
}
