import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/settings_words.dart';
import 'admin_attention.dart';

import 'package:flutter/widgets.dart' show IconData;

/// 後台首頁的文字：每一件要處理的事、每一區的名稱與圖示。
typedef TodoWords = ({String title, String hint});

String dateOnlyWords(num at) => at <= 0 ? '—' : dateWords(clockTime(at));

TodoWords todoWords(AdminTodo item) {
  final v = {
    ...item.vars,
    'time': item.at == null ? '' : whenWords(item.at!),
    'date': item.at == null ? '' : dateOnlyWords(item.at!),
    'gap': item.gap == null ? '' : spanWords(item.gap!),
    'name': item.purpose == null ? '' : purposeWords(item.purpose!),
  };
  return switch (item.id) {
    'backupFailed' => (
      title: trKey('uiAdminTodoBackupFailedTitle'),
      hint: trKey('uiAdminTodoBackupFailedHint', v),
    ),
    'backupStale' => (
      title: trKey('uiAdminTodoBackupStaleTitle'),
      hint: trKey('uiAdminTodoBackupStaleHint', v),
    ),
    'backupNone' => (
      title: trKey('uiAdminTodoBackupNoneTitle'),
      hint: trKey('uiAdminTodoBackupNoneHint'),
    ),
    'backupUnset' => (
      title: trKey('uiAdminTodoBackupUnsetTitle'),
      hint: trKey('uiAdminTodoBackupUnsetHint'),
    ),
    'backupOld' => (
      title: trKey('uiAdminTodoBackupOldTitle', v),
      hint: trKey('uiAdminTodoBackupOldHint', v),
    ),
    'keysBroken' => (
      title: trKey('uiAdminTodoKeysBrokenTitle'),
      hint: trKey('uiAdminTodoKeysBrokenHint'),
    ),
    'keysFailed' => (
      title: trKey('uiAdminTodoKeysFailedTitle', v),
      hint: trKey('uiAdminTodoKeysFailedHint'),
    ),
    'keysPaused' => (
      title: trKey('uiAdminTodoKeysPausedTitle', v),
      hint: trKey('uiAdminTodoKeysPausedHint'),
    ),
    'keysRunning' => (
      title: trKey('uiAdminTodoKeysRunningTitle', v),
      hint: trKey('uiAdminTodoKeysRunningHint'),
    ),
    'certBroken' => (
      title: trKey('uiAdminTodoCertBrokenTitle'),
      hint: trKey('uiAdminTodoCertBrokenHint'),
    ),
    'certExpired' => (
      title: trKey('uiAdminTodoCertExpiredTitle', v),
      hint: trKey('uiAdminTodoCertExpiredHint'),
    ),
    'certSoon' => (
      title: trKey('uiAdminTodoCertSoonTitle', v),
      hint: trKey('uiAdminTodoCertSoonHint'),
    ),
    'clockAhead' => (
      title: trKey('uiAdminTodoClockAheadTitle', v),
      hint: trKey('uiAdminTodoClockAheadHint'),
    ),
    'clockBehind' => (
      title: trKey('uiAdminTodoClockBehindTitle', v),
      hint: trKey('uiAdminTodoClockBehindHint'),
    ),
    'clockOffset' => (
      title: trKey('uiAdminTodoClockOffsetTitle', v),
      hint: trKey('uiAdminTodoClockOffsetHint'),
    ),
    'mailNeeded' => (
      title: trKey('uiAdminTodoMailNeededTitle', v),
      hint: trKey('uiAdminTodoMailNeededHint'),
    ),
    'mailUnset' => (
      title: trKey('uiAdminTodoMailUnsetTitle'),
      hint: trKey('uiAdminTodoMailUnsetHint'),
    ),
    'reportsFailed' => (
      title: trKey('uiAdminTodoReportsFailedTitle', v),
      hint: trKey('uiAdminTodoReportsFailedHint'),
    ),
    'pushUnset' => (
      title: trKey('uiAdminTodoPushUnsetTitle'),
      hint: trKey('uiAdminTodoPushUnsetHint'),
    ),
    'stocksFailed' => (
      title: trKey('uiAdminTodoStocksFailedTitle'),
      hint: trKey('uiAdminTodoStocksFailedHint', v),
    ),
    _ => (
      title: trKey('uiAdminTodoLoginsFailedTitle', v),
      hint: trKey('uiAdminTodoLoginsFailedHint', v),
    ),
  };
}

String sectionName(AdminSection section) => switch (section) {
  AdminSection.users => trKey('uiAdminSectionsUsers'),
  AdminSection.signup => trKey('uiAdminSectionsSignup'),
  AdminSection.logins => trKey('uiAdminSectionsLogins'),
  AdminSection.email => trKey('uiAdminSectionsEmail'),
  AdminSection.push => trKey('uiAdminSectionsPush'),
  AdminSection.reports => trKey('uiAdminSectionsReports'),
  AdminSection.stocks => trKey('uiAdminSectionsStocks'),
  AdminSection.ai => trKey('uiAdminSectionsAi'),
  AdminSection.backup => trKey('uiAdminSectionsBackup'),
  AdminSection.photos => trKey('uiAdminSectionsPhotos'),
  AdminSection.audit => trKey('uiAdminSectionsAudit'),
  AdminSection.keys => trKey('uiAdminSectionsKeys'),
  AdminSection.certs => trKey('uiAdminSectionsCerts'),
  AdminSection.time => trKey('uiAdminSectionsTime'),
};

IconData sectionIcon(AdminSection section) => switch (section) {
  AdminSection.users => ApIcons.users,
  AdminSection.signup => ApIcons.shieldCheck,
  AdminSection.logins => ApIcons.logIn,
  AdminSection.email => ApIcons.mail,
  AdminSection.push => ApIcons.bellRing,
  AdminSection.reports => ApIcons.calendarClock,
  AdminSection.stocks => ApIcons.trendingUp,
  AdminSection.ai => ApIcons.messageSquareText,
  AdminSection.backup => ApIcons.databaseBackup,
  AdminSection.photos => ApIcons.image,
  AdminSection.audit => ApIcons.fileClock,
  AdminSection.keys => ApIcons.keyRound,
  AdminSection.certs => ApIcons.fileKey,
  AdminSection.time => ApIcons.clock,
};

const _people = [AdminSection.users, AdminSection.signup, AdminSection.logins];
const _service = [
  AdminSection.email,
  AdminSection.push,
  AdminSection.reports,
  AdminSection.stocks,
  AdminSection.ai,
];
const _data = [AdminSection.backup, AdminSection.photos, AdminSection.audit];
const _security = [AdminSection.keys, AdminSection.certs, AdminSection.time];

/// 依要做的事分四組，和網頁相同。
List<(String, List<AdminSection>)> sectionGroups() => [
  (trKey('uiAdminGroupsPeople'), _people),
  (trKey('uiAdminGroupsService'), _service),
  (trKey('uiAdminGroupsData'), _data),
  (trKey('uiAdminGroupsSecurity'), _security),
];

/// 一般使用者、一般管理員、超級管理員。
String adminRoleOf(Json user) => user['isAdmin'] != true
    ? 'user'
    : user['adminRole'] == 'readonly' || user['isSuperAdmin'] == false
    ? 'readonly'
    : 'super';

String adminRoleName(String role) => switch (role) {
  'super' => trKey('uiAdminRoleSuper'),
  'readonly' => trKey('uiAdminRoleReadonly'),
  _ => trKey('uiAdminRoleUser'),
};

String adminRoleHint(String role) => switch (role) {
  'super' => trKey('uiAdminRoleHintSuper'),
  'readonly' => trKey('uiAdminRoleHintReadonly'),
  _ => trKey('uiAdminRoleHintUser'),
};

/// 後台登入紀錄的方式。
String adminMethodWords(String method) => switch (method) {
  'google' => 'Google',
  'passkey' => 'Passkey',
  'line' => 'LINE',
  'apple' => trKey('uiAdminLoginsMethodApple'),
  'password' => trKey('uiAdminLoginsMethodPassword'),
  _ when method.contains('recovery') => trKey('uiAdminLoginsMethodRecovery'),
  '' => trKey('uiAdminLoginsMethodOther'),
  _ => method,
};

/// 登入失敗的原因，沒有對應的說法時寫原本的代號。
String loginReasonWords(String reason) => switch (reason) {
  'account_mismatch' => trKey('uiAdminLoginsReasonAccountMismatch'),
  'apple_duplicate_link' => trKey('uiAdminLoginsReasonAppleDuplicateLink'),
  'apple_email_unverified' => trKey('uiAdminLoginsReasonAppleEmailUnverified'),
  'apple_explicit_link_required' => trKey(
    'uiAdminLoginsReasonAppleExplicitLinkRequired',
  ),
  'account_disabled' => trKey('uiAdminLoginsReasonAccountDisabled'),
  'credential_not_found' => trKey('uiAdminLoginsReasonCredentialNotFound'),
  'verification_failed' => trKey('uiAdminLoginsReasonVerificationFailed'),
  'turnstile_failed' => trKey('uiAdminLoginsReasonTurnstileFailed'),
  'email_unverified' => trKey('uiAdminLoginsReasonEmailUnverified'),
  'google_account_mismatch' => trKey(
    'uiAdminLoginsReasonGoogleAccountMismatch',
  ),
  'other_account' => trKey('uiAdminLoginsReasonOtherAccount'),
  'binding_mismatch' => trKey('uiAdminLoginsReasonBindingMismatch'),
  'invalid_redirect_uri' => trKey('uiAdminLoginsReasonInvalidRedirectUri'),
  'email_already_registered' => trKey(
    'uiAdminLoginsReasonEmailAlreadyRegistered',
  ),
  'invalid_identity_token' => trKey('uiAdminLoginsReasonInvalidIdentityToken'),
  'unknown' => trKey('uiAdminLoginsReasonUnknown'),
  _ when reason.startsWith('integrity_') => trKey(
    'uiAdminLoginsReasonIntegrity',
  ),
  _ => reason,
};
