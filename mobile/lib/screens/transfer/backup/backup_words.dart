import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../add/plain_error.dart';
import '../../plan/plan_save.dart' show planUncertain;
import '../../settings/confirm_identity.dart';

/// 伺服器收的還原檔上限，超過的不用傳完才知道。
const maxBackupBytes = 200 * 1024 * 1024 + 1024;

/// 加密備份檔開頭的三個字。
const backupMark = 'APB';

/// 規則和網頁的 lib/backupPassphrase.ts、伺服器的 ValidPassphrase 相同。
bool goodPassphrase(String text) =>
    text.trim().isNotEmpty &&
    !text.contains(RegExp(r'[\r\n]')) &&
    // 落單的代理字元加密後，以後打不出同樣的密語。
    !text.runes.any((c) => c >= 0xd800 && c <= 0xdfff) &&
    utf8.encode(text).length <= 1024 &&
    text.runes.length >= 16;

/// 不知道伺服器有沒有做完。備份的失敗，伺服器會附上代碼，那是確定沒有做成；
/// 逾時和中間的機器回的錯誤，就算附了說明也不知道結果。
bool backupUnsure(Object error) {
  if (!planUncertain(error)) return false;
  return !(error is ApiException &&
      error.code.isNotEmpty &&
      !const {0, 408, 502, 504}.contains(error.statusCode));
}

/// 確定沒有做成的原因。伺服器會說明備份檔哪裡有問題、資料庫為什麼不能寫入，直接顯示。
String backupError(Object error, String fallback) => switch (error) {
  AddRefusal(:final message) => message,
  ApiException(statusCode: 413) => trKey(
    'featuresDataTransferDatabaseUploadTooLarge',
  ),
  ApiException(serverOld: true) => plainError(error),
  ApiException(:final message)
      when message.runes.any((c) => c > 0x7f) && !message.contains('HTTP') =>
    message,
  _ => fallback,
};

/// 沒有通過身分確認，原因已經說過了。
class IdentityRefused implements Exception {
  const IdentityRefused();
}

/// 先確認是本人再做 [work]。伺服器說太久了（什麼都還沒做），就再確認一次。
/// [ask] 是 false 時只有伺服器要求才確認。
Future<T> withIdentity<T>(
  BuildContext context,
  Future<T> Function() work, {
  bool ask = true,
}) async {
  Future<void> confirm() async {
    if (!context.mounted || !await confirmIdentity(context)) {
      throw const IdentityRefused();
    }
  }

  if (ask) await confirm();
  try {
    return await work();
  } on ApiException catch (error) {
    if (!error.reauthRequired) rethrow;
    await confirm();
    return work();
  }
}

String sizeWords(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).ceil()} KB';
  final mb = bytes / (1024 * 1024);
  return mb < 1024
      ? '${mb.toStringAsFixed(1)} MB'
      : '${(mb / 1024).toStringAsFixed(2)} GB';
}

/// 自動備份的時段照臺北時間切，所以固定寫臺北時間，和網頁相同。
String taipeiWords(Object? at) {
  if (at is! num || at <= 0) return trKey('featuresDataTransferResticNone');
  final time = DateTime.fromMillisecondsSinceEpoch(
    at.toInt(),
    isUtc: true,
  ).add(const Duration(hours: 8));
  String two(int n) => '$n'.padLeft(2, '0');
  return '${time.year}/${time.month}/${time.day} '
      '${two(time.hour)}:${two(time.minute)}';
}

String resticRunWords(Object? status) => switch (status) {
  'queued' => trKey('featuresDataTransferResticStatusQueued'),
  'running' => trKey('featuresDataTransferResticStatusRunning'),
  'success' => trKey('featuresDataTransferResticStatusSuccess'),
  'failed' => trKey('featuresDataTransferResticStatusFailed'),
  _ => trKey('uiTransferResticNever'),
};

String resticErrorWords(Object? code) => switch (code) {
  'database_connection_failed' => trKey(
    'featuresDataTransferResticErrorsDatabase_connection_failed',
  ),
  'database_export_failed' => trKey(
    'featuresDataTransferResticErrorsDatabase_export_failed',
  ),
  'app_data_read_failed' => trKey(
    'featuresDataTransferResticErrorsApp_data_read_failed',
  ),
  'attachment_missing' => trKey(
    'featuresDataTransferResticErrorsAttachment_missing',
  ),
  'attachment_read_failed' => trKey(
    'featuresDataTransferResticErrorsAttachment_read_failed',
  ),
  'attachment_size_changed' => trKey(
    'featuresDataTransferResticErrorsAttachment_size_changed',
  ),
  'attachment_decryption_failed' => trKey(
    'featuresDataTransferResticErrorsAttachment_decryption_failed',
  ),
  'invalid_known_gaps' => trKey(
    'featuresDataTransferResticErrorsInvalid_known_gaps',
  ),
  'invalid_backup_recipient' => trKey(
    'featuresDataTransferResticErrorsInvalid_backup_recipient',
  ),
  'repository_unavailable' => trKey(
    'featuresDataTransferResticErrorsRepository_unavailable',
  ),
  'repository_locked' => trKey(
    'featuresDataTransferResticErrorsRepository_locked',
  ),
  'repository_credentials_invalid' => trKey(
    'featuresDataTransferResticErrorsRepository_credentials_invalid',
  ),
  'repository_not_initialized' => trKey(
    'featuresDataTransferResticErrorsRepository_not_initialized',
  ),
  'restic_unavailable' => trKey(
    'featuresDataTransferResticErrorsRestic_unavailable',
  ),
  'snapshot_incomplete' => trKey(
    'featuresDataTransferResticErrorsSnapshot_incomplete',
  ),
  'snapshot_verification_failed' => trKey(
    'featuresDataTransferResticErrorsSnapshot_verification_failed',
  ),
  'restore_in_progress' => trKey(
    'featuresDataTransferResticErrorsRestore_in_progress',
  ),
  _ => trKey('featuresDataTransferResticRequestFailed'),
};
