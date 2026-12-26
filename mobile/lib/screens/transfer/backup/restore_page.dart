import 'package:material_ui/material_ui.dart';

import '../../../api/backup_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../platform/file_exchange.dart';
import '../../../ui/ui.dart';
import '../../add/plain_error.dart' show AddRefusal;
import '../../settings/settings_parts.dart';
import 'backup_form.dart';
import 'backup_watch.dart';
import 'backup_words.dart';
import 'passphrase_page.dart';

/// 還原整站：先說會蓋掉什麼、伺服器會先留一份副本，輸入密語和「還原」兩個字，
/// 確認身分以後才上傳。結果寫在 [BackupWatch.restore]，由備份那張卡片顯示。
class RestorePage extends StatefulWidget {
  const RestorePage({super.key, required this.picked, required this.encrypted});

  final PickedFile picked;

  /// 加密的備份用當時的密語；舊版的 .sql 沒有加密，要另外設一組保護副本。
  final bool encrypted;

  @override
  State<RestorePage> createState() => _RestorePageState();
}

enum _Step { none, identity, sending }

class _RestorePageState extends State<RestorePage> {
  final _phrase = TextEditingController(),
      _again = TextEditingController(),
      _typed = TextEditingController();
  _Step _step = _Step.none;
  String? _error;
  (int, int)? _sent;

  static String get _word => trKey('uiTransferRestoreWord');
  bool get _ready => _typed.text.trim() == _word;
  bool get _busy => _step != _Step.none;

  @override
  void dispose() {
    _phrase.dispose();
    _again.dispose();
    _typed.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_busy || !_ready) return;
    final phrase = _phrase.text;
    final wrong = !goodPassphrase(phrase)
        ? trKey('featuresDataTransferDatabasePassphraseHelp')
        : !widget.encrypted && phrase != _again.text
        ? trKey('featuresDataTransferDatabasePassphraseMismatch')
        : null;
    setState(() => _error = wrong);
    if (wrong != null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _step = _Step.identity;
      _sent = null;
    });
    String? error;
    try {
      final settled = await withIdentity(context, () => _restore(phrase));
      if (settled) {
        _phrase.clear();
        _again.clear();
        if (mounted) apClose(context);
        return;
      }
    } on IdentityRefused {
      await BackupWatch.restore.finish();
    } catch (failure) {
      error = backupError(
        failure,
        trKey('featuresDataTransferMessagesDbRestoreFailed'),
      );
    }
    if (!mounted) return;
    setState(() {
      _step = _Step.none;
      _error = error;
    });
  }

  /// 送出去了，結果已經知道或之後再查，都回傳 true。沒有開始時丟出原因。
  Future<bool> _restore(String phrase) async {
    final watch = BackupWatch.restore;
    try {
      await watch.begin();
    } catch (error) {
      throw notSent(error);
    }
    if (mounted) {
      setState(() {
        _step = _Step.sending;
        _sent = null;
      });
    }
    try {
      final reply = await ApiClient.instance.restoreSite(
        widget.picked.file,
        name: widget.picked.name,
        passphrase: phrase,
        onProgress: (sent, total) {
          if (mounted) setState(() => _sent = (sent, total));
        },
      );
      if (reply['ok'] != true) throw const FormatException('沒有說做好了');
      await watch.finish(restoreDone(reply['beforeRestorePath'], signIn: true));
    } catch (error) {
      if (backupUnsure(error)) {
        // 檔案還沒傳完就斷線，伺服器收不到完整的備份，一定沒有還原。
        final sent = _sent;
        if (mounted && (sent == null || sent.$1 < sent.$2)) {
          await watch.finish();
          throw AddRefusal(trKey('uiTransferRestoreIncomplete'));
        }
        watch.lost();
        return true;
      }
      if (error is! ApiException || !error.code.startsWith('RESTORE_FAILED')) {
        await watch.finish();
        rethrow;
      }
      // 已經動手才失敗的，副本在哪裡很重要，離開這一頁也要看得到。
      // 資料庫沒有救回來時，操作紀錄也讀不到，所以先看回應裡的。
      final path = error.snapshotPath ?? await watch.snapshot();
      await watch.finish(restoreFailed(error.message, path));
    }
    return true;
  }

  String get _status {
    if (_step == _Step.identity) return trKey('uiTransferRestoreIdentity');
    final sent = _sent;
    if (sent != null && sent.$1 >= sent.$2) return trKey('uiAppBackupHandling');
    return [
      trKey('uiAppBackupUploading'),
      if (sent != null)
        trKey('uiAppBackupSent', {
          'sent': sizeWords(sent.$1),
          'total': sizeWords(sent.$2),
        }),
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final (sent, total) = _sent ?? (0, 0);
    return ListenableBuilder(
      listenable: _typed,
      builder: (context, _) => BackupForm(
        title: trKey('uiTransferRestoreTitle'),
        action: trKey('uiTransferRestoreGo'),
        danger: true,
        onGo: _ready ? _go : null,
        busy: _busy,
        error: _error,
        status: _status,
        progress: _step == _Step.sending && total > 0 && sent < total
            ? sent / total
            : null,
        children: [
          SettingNotice(trKey('uiTransferRestoreImpact')),
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trKey('uiTransferRestoreFile'),
                  style: ApType.body.copyWith(color: p.text2),
                ),
                Text(widget.picked.name, style: ApType.row),
                Text(
                  sizeWords(widget.picked.size),
                  style: ApType.sub.copyWith(color: p.text2),
                ),
              ],
            ),
          ),
          EffectList([
            trKey('uiTransferRestoreCopy'),
            trKey('uiTransferRestoreOthers'),
            trKey('uiTransferRestoreAfter'),
          ]),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ApButton.outline(
              label: trKey('uiTransferRestoreBackupFirst'),
              onPressed: _busy
                  ? null
                  : () async {
                      if (await PassphrasePage.open(context) &&
                          context.mounted) {
                        apToast(context, trKey('uiTransferDatabaseDownloaded'));
                      }
                    },
            ),
          ),
          ApField(
            label: trKey('featuresDataTransferDatabasePassphraseLabel'),
            controller: _phrase,
            helper: trKey(
              widget.encrypted
                  ? 'uiTransferRestoreOldPassphrase'
                  : 'featuresDataTransferDatabaseLegacyPassphraseHelp',
            ),
            obscureText: true,
            enabled: !_busy,
            textInputAction: TextInputAction.next,
          ),
          if (!widget.encrypted)
            ApField(
              label: trKey(
                'featuresDataTransferDatabasePassphraseConfirmation',
              ),
              controller: _again,
              obscureText: true,
              enabled: !_busy,
              textInputAction: TextInputAction.next,
            ),
          ApField(
            label: trKey('uiTransferRestoreType', {'word': _word}),
            controller: _typed,
            enabled: !_busy,
          ),
          Text(
            trKey('uiAppBackupStay'),
            style: ApType.sub.copyWith(color: p.text2),
          ),
        ],
      ),
    );
  }
}
