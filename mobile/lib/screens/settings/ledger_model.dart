import 'dart:convert';

import '../../l10n.dart';

/// 共用帳本的一位成員。
class LedgerMember {
  LedgerMember.fromJson(Map<String, dynamic> json)
    : id = '${json['id'] ?? ''}',
      email = '${json['email'] ?? ''}',
      displayName = '${json['displayName'] ?? ''}',
      role = '${json['role'] ?? 'viewer'}';

  final String id, email, displayName, role;

  String get name => displayName.isEmpty ? email : displayName;
}

/// 寄出去、對方還沒加入的邀請。
class LedgerInvitation {
  LedgerInvitation.fromJson(Map<String, dynamic> json)
    : id = '${json['id'] ?? ''}',
      email = '${json['email'] ?? ''}',
      role = '${json['role'] ?? 'viewer'}',
      expiresAt = json['expiresAt'] as num? ?? 0,
      status = '${json['status'] ?? ''}';

  final String id, email, role;
  final num expiresAt;

  /// `pending`、`expired`、`declined`。比較舊的伺服器只給等待中的，沒有這一項，
  /// 那時對方也還不能一登入就看到邀請。
  final String status;

  bool get expired => status == 'expired';
  bool get declined => status == 'declined';
  bool get pending => !expired && !declined;
}

/// 誰做了什麼。
class LedgerLogEntry {
  LedgerLogEntry.fromJson(Map<String, dynamic> json)
    : actorId = '${json['actorUserId'] ?? ''}',
      actorEmail = '${json['actorEmail'] ?? ''}',
      action = '${json['action'] ?? ''}',
      resourceType = '${json['resourceType'] ?? ''}',
      resourceId = '${json['resourceId'] ?? ''}',
      result = '${json['result'] ?? ''}',
      metadata = '${json['metadata'] ?? ''}',
      createdAt = json['createdAt'] as num? ?? 0;

  final String actorId, actorEmail, action, resourceType, resourceId, result;
  final String metadata;
  final num createdAt;

  bool get denied => result.startsWith('denied');
  bool get failed => result != 'success';
}

String ledgerRoleName(String role) => switch (role) {
  'owner' => trKey('uiLedgersRoleOwner'),
  'viewer' => trKey('uiLedgersRoleViewer'),
  _ => trKey('uiLedgersRoleEditor'),
};

/// 這個權限能做什麼。
String ledgerRoleDoes(String role) => switch (role) {
  'owner' => trKey('uiLedgersDoesOwner'),
  'viewer' => trKey('uiLedgersDoesViewer'),
  _ => trKey('uiLedgersDoesEditor'),
};

/// 對自己說的話：你在這本帳能做什麼。
String ledgerRoleYou(String role) => switch (role) {
  'owner' => trKey('uiLedgersYouOwner'),
  'viewer' => trKey('uiLedgersYouViewer'),
  _ => trKey('uiLedgersYouEditor'),
};

String _what(String type) => switch (type) {
  'transactions' => trKey('uiLedgersWhatTransactions'),
  'accounts' || 'repayment-plans' => trKey('uiLedgersWhatAccounts'),
  'categories' => trKey('uiLedgersWhatCategories'),
  'tags' => trKey('uiLedgersWhatTags'),
  'budgets' => trKey('uiLedgersWhatBudgets'),
  'goals' => trKey('uiLedgersWhatGoals'),
  'recurring' => trKey('uiLedgersWhatRecurring'),
  _ when type.startsWith('stock') => trKey('uiLedgersWhatStocks'),
  _ => trKey('uiLedgersWhatOther'),
};

/// 操作紀錄存的是程式用的代號，換成「做了什麼」。和網頁的 `tellAudit` 相同。
/// [nameOf] 依識別碼找成員的名稱。
String tellLedgerLog(
  LedgerLogEntry entry,
  String Function(String id, String email) nameOf,
) {
  Map<String, dynamic> extra;
  try {
    extra = (jsonDecode(entry.metadata) as Map).cast<String, dynamic>();
  } catch (_) {
    extra = const {}; // 舊的紀錄沒有內容
  }
  final email = extra['email'] is String ? extra['email'] as String : '';
  final given = '${extra['role'] ?? ''}';
  final role = ledgerRoleName(
    const ['owner', 'editor', 'viewer'].contains(given) ? given : 'viewer',
  );
  final name = nameOf(entry.resourceId, email);
  switch (entry.action) {
    case 'ledger.created':
      return trKey('uiLedgersActCreated');
    case 'ledger.renamed':
      return trKey('uiAppSettingsLogRenamed');
    case 'member.invited':
      return trKey('uiLedgersActInvited', {'email': email, 'role': role});
    case 'member.role_changed':
      return trKey('uiLedgersActRoleChanged', {'name': name, 'role': role});
    case 'member.removed':
      return trKey('uiLedgersActRemoved', {'name': name});
    case 'member.left':
      return trKey('uiLedgersActLeft');
    case 'ledger.ownership_transferred':
      return trKey('uiLedgersActHanded', {'name': name});
    case 'invitation.revoked':
      return trKey('uiLedgersActRevoked');
    case 'invitation.accepted':
      return trKey('uiLedgersActAccepted');
    case 'invitation.declined':
      return trKey('uiLedgersActDeclined');
    case 'recurring.generated':
      return trKey('uiLedgersActRecurring');
    case 'stock_recurring.generated':
      return trKey('uiLedgersActStockRecurring');
  }
  final what = {'what': _what(entry.resourceType)};
  if (entry.action.startsWith('MCP ')) return trKey('uiLedgersActTool', what);
  return switch (entry.action.split(' ').first) {
    'POST' => trKey('uiLedgersActAdd', what),
    'DELETE' => trKey('uiLedgersActDelete', what),
    _ => trKey('uiLedgersActEdit', what),
  };
}
