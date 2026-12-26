import 'dart:async';
import 'dart:io' show File;

import 'package:material_ui/material_ui.dart';

import '../../../api/backup_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../platform/file_exchange.dart';
import '../../../ui/ui.dart';
import '../../add/plain_error.dart';
import 'backup_form.dart';
import 'backup_watch.dart';
import 'backup_words.dart';

/// 下載整站備份，或上傳到 MEGA S4：先設一組密語。做好了才回傳 true。
class PassphrasePage extends StatefulWidget {
  const PassphrasePage.download({super.key}) : cloud = false;
  const PassphrasePage.cloud({super.key}) : cloud = true;

  final bool cloud;

  static Future<bool> open(BuildContext context, {bool cloud = false}) async =>
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => cloud
              ? const PassphrasePage.cloud()
              : const PassphrasePage.download(),
        ),
      ) ??
      false;

  @override
  State<PassphrasePage> createState() => _PassphrasePageState();
}

class _PassphrasePageState extends State<PassphrasePage> {
  final _phrase = TextEditingController(), _again = TextEditingController();
  bool _busy = false;
  String? _error;
  int _got = 0;

  @override
  void dispose() {
    _phrase.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_busy) return;
    final phrase = _phrase.text;
    final wrong = !goodPassphrase(phrase)
        ? trKey('featuresDataTransferDatabasePassphraseHelp')
        : phrase != _again.text
        ? trKey('featuresDataTransferDatabasePassphraseMismatch')
        : null;
    setState(() => _error = wrong);
    if (wrong != null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _got = 0;
    });
    String? error;
    var done = false;
    try {
      if (widget.cloud) {
        done = await _upload(phrase);
      } else {
        error = await _download(phrase);
        done = error == null;
      }
    } on IdentityRefused {
      // 原因已經說過了。
    } catch (failure) {
      error = _reason(failure);
    }
    if (!mounted) return;
    if (done) {
      _phrase.clear();
      _again.clear();
      return apClose(context, true);
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  String _reason(Object failure) {
    if (widget.cloud) {
      return backupError(
        failure,
        trKey('featuresDataTransferMessagesMegaBackupFailed'),
      );
    }
    if (!backupUnsure(failure)) {
      return backupError(
        failure,
        trKey('featuresDataTransferMessagesDbExportFailed'),
      );
    }
    return switch (failure) {
      ApiException(statusCode: >= 500) => plainError(failure),
      FormatException() => trKey('uiAppBackupNotABackup'),
      _ => trKey('uiTransferDatabaseDownloadOffline'),
    };
  }

  /// 回傳沒有存好的原因。
  Future<String?> _download(String phrase) async {
    final got = await withIdentity(
      context,
      () => ApiClient.instance.downloadSiteBackup(
        phrase,
        onProgress: (received) {
          if (mounted) setState(() => _got = received);
        },
      ),
    );
    if (!_isBackup(got.file)) {
      unawaited(got.file.delete().then((_) {}, onError: (_) {}));
      throw const FormatException('不是備份檔');
    }
    final kept = await FileExchange.instance.save(
      got.file,
      name: got.name,
      mime: got.mime,
    );
    return kept ? null : trKey('uiAppBackupNotKept');
  }

  /// 不確定時也離開這一頁，由備份那張卡片繼續查。
  Future<bool> _upload(String phrase) async {
    final watch = BackupWatch.cloud;
    try {
      await watch.begin();
    } catch (error) {
      throw notSent(error);
    }
    if (!mounted) {
      await watch.finish();
      throw const IdentityRefused();
    }
    try {
      final reply = await withIdentity(
        context,
        ask: false,
        () => ApiClient.instance.uploadToMega(phrase),
      );
      if (reply['ok'] != true) throw const FormatException('沒有說做好了');
      await watch.finish(cloudDone(reply['bucket'], reply['key']));
    } on IdentityRefused {
      await watch.finish();
      rethrow;
    } catch (error) {
      if (!backupUnsure(error)) {
        await watch.finish();
        rethrow;
      }
      watch.lost();
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final cloud = widget.cloud;
    return BackupForm(
      title: trKey(
        cloud ? 'uiTransferPassphraseCloud' : 'uiTransferPassphraseDownload',
      ),
      action: trKey(
        cloud
            ? 'uiTransferPassphraseCloudGo'
            : 'uiTransferPassphraseDownloadGo',
      ),
      onGo: _go,
      busy: _busy,
      error: _error,
      status: [
        trKey(
          cloud
              ? 'uiTransferPassphraseCloudWorking'
              : 'uiTransferPassphraseDownloadWorking',
        ),
        if (_got > 0) trKey('uiAppBackupGot', {'size': sizeWords(_got)}),
      ].join('\n'),
      children: [
        Text(
          trKey('uiTransferPassphraseHint'),
          style: ApType.body.copyWith(color: context.ap.text2),
        ),
        ApField(
          label: trKey('featuresDataTransferDatabasePassphraseLabel'),
          controller: _phrase,
          helper: trKey('uiTransferPassphraseRule'),
          obscureText: true,
          enabled: !_busy,
          autofillHints: const [AutofillHints.newPassword],
          textInputAction: TextInputAction.next,
        ),
        ApField(
          label: trKey('featuresDataTransferDatabasePassphraseConfirmation'),
          controller: _again,
          obscureText: true,
          enabled: !_busy,
          autofillHints: const [AutofillHints.newPassword],
          onSubmitted: (_) => _go(),
        ),
        Text(
          trKey('uiAppBackupStay'),
          style: ApType.sub.copyWith(color: context.ap.text2),
        ),
      ],
    );
  }
}

/// 加密的備份檔開頭一定是 [backupMark]。別的內容存下來，要還原時才會發現不能用。
bool _isBackup(File file) =>
    readMark(file) == backupMark && file.lengthSync() > 64;

/// 檔案的前三個字。
String readMark(File file) {
  final open = file.openSync();
  try {
    return String.fromCharCodes(open.readSync(backupMark.length));
  } finally {
    open.closeSync();
  }
}

/// 送出以前就連不上，確定什麼都沒有做。
Object notSent(Object error) =>
    backupUnsure(error) ? AddRefusal(trKey('uiAppBackupNotSent')) : error;
