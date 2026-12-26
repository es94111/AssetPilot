import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../platform/file_exchange.dart';
import '../../../ui/ui.dart';
import '../../settings/settings_parts.dart';
import 'backup_form.dart';
import 'backup_watch.dart';
import 'backup_words.dart';
import 'passphrase_page.dart';
import 'restore_page.dart';

/// 下載整站備份與還原，只有超級管理員看得到。
class DatabaseCard extends StatefulWidget {
  const DatabaseCard({super.key, this.onBackedUp});

  final VoidCallback? onBackedUp;

  @override
  State<DatabaseCard> createState() => _DatabaseCardState();
}

class _DatabaseCardState extends State<DatabaseCard>
    with AskEveryTen<DatabaseCard> {
  final _watch = BackupWatch.restore;
  BackupOutcome? _said;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    _watch.addListener(_onWatch);
  }

  @override
  void dispose() {
    _watch.removeListener(_onWatch);
    super.dispose();
  }

  @override
  void refresh() => unawaited(_check());

  Future<void> _check() async {
    if (await _watch.check() || !mounted) return;
    // 登入頁馬上會換上來，提示要放在最外層才看得到。
    apToast(
      Navigator.of(context, rootNavigator: true).context,
      trKey('uiAppBackupSignedOut'),
      kind: ApToastKind.error,
    );
  }

  /// 還原好了，手機上其他頁都還是舊的內容，不能讓人繼續改，請他馬上重新登入。
  void _onWatch() {
    final outcome = _watch.outcome;
    if (outcome == null || !outcome.signIn) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 「匯入匯出」和後台可能同時開著，只問一次。
      if (!mounted || _watch.asking) return;
      _watch.asking = true;
      unawaited(_signIn(outcome));
    });
  }

  Future<void> _signIn(BackupOutcome outcome) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final [title, body] = outcome.text.split('\n');
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _SignInDialog(title: title, body: body),
    );
    _watch.asking = false;
    _watch.dismiss();
    if (navigator.mounted) navigator.popUntil((route) => route.isFirst);
  }

  Future<void> _download() async {
    setState(() => _said = null);
    _watch.dismiss();
    if (!await PassphrasePage.open(context) || !mounted) return;
    setState(
      () => _said = (
        kind: NoticeKind.good,
        text: trKey('uiTransferDatabaseDownloaded'),
        signIn: false,
      ),
    );
    widget.onBackedUp?.call();
  }

  Future<void> _choose() async {
    if (_picking || _watch.busy) return;
    setState(() {
      _picking = true;
      _said = null;
    });
    _watch.dismiss();
    String? wrong;
    PickedFile? picked;
    var encrypted = false;
    try {
      picked = await FileExchange.instance.pick(
        extensions: const ['apb', 'sql'],
      );
      if (picked != null) {
        encrypted = readMark(picked.file) == backupMark;
        if (picked.size > maxBackupBytes) {
          wrong = trKey('featuresDataTransferDatabaseUploadTooLarge');
        } else if (!encrypted && !picked.name.toLowerCase().endsWith('.sql')) {
          wrong = trKey('featuresDataTransferDatabaseInvalidBackup');
        }
      }
    } catch (error) {
      wrong = backupError(
        error,
        trKey('featuresDataTransferDatabaseInvalidBackup'),
      );
    }
    if (mounted) {
      setState(() {
        _picking = false;
        if (wrong != null) {
          _said = (kind: NoticeKind.bad, text: wrong, signIn: false);
        }
      });
    }
    if (picked == null) return;
    if (wrong == null && mounted) {
      final file = picked;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => RestorePage(picked: file, encrypted: encrypted),
        ),
      );
      refresh();
    }
    await picked.discard();
  }

  /// 還不知道結果時說到哪裡了。
  Widget _waiting() => SettingNotice(
    trKey(
      _watch.sending
          ? 'uiAppBackupSending'
          : _watch.paused
          ? 'uiAppBackupPaused'
          : _watch.unreachable
          ? 'uiAppBackupUnreachable'
          : 'uiAppBackupChecking',
    ),
    live: true,
    action: _watch.sending
        ? null
        : ApButton.outline(
            label: trKey('uiAppBackupCheckNow'),
            onPressed: refresh,
          ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _watch,
    builder: (context, _) {
      final outcome = _watch.outcome;
      // 要重新登入的寫在視窗上，後面不用再寫一次。
      final said = outcome?.signIn == true ? null : outcome ?? _said;
      return SettingGroup(
        title: trKey('uiTransferDatabaseTitle'),
        hint: trKey('uiTransferDatabaseHint'),
        foot: [
          if (_watch.busy) _waiting(),
          if (said != null)
            SettingNotice(said.text, kind: said.kind, live: true),
          _Task(
            name: trKey('uiTransferDatabaseDownloadTitle'),
            hint: trKey('uiTransferDatabaseDownloadHint'),
            button: ApButton.outline(
              label: trKey('featuresDataTransferDatabaseDownload'),
              icon: ApIcons.download,
              onPressed: _watch.busy ? null : _download,
            ),
          ),
          Divider(height: 1, color: context.ap.line),
          _Task(
            name: trKey('uiTransferDatabaseRestoreTitle'),
            hint: trKey('uiTransferDatabaseRestoreHint'),
            button: ApButton.danger(
              label: trKey('uiTransferDatabaseChoose'),
              icon: ApIcons.upload,
              busy: _picking,
              onPressed: _watch.busy ? null : _choose,
            ),
          ),
        ],
      );
    },
  );
}

class _Task extends StatelessWidget {
  const _Task({required this.name, required this.hint, required this.button});

  final String name, hint;
  final Widget button;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(name, style: ApType.row),
      Text(hint, style: ApType.sub.copyWith(color: context.ap.text2)),
      const SizedBox(height: 8),
      button,
    ],
  );
}

/// 只有重新登入一條路。
class _SignInDialog extends StatefulWidget {
  const _SignInDialog({required this.title, required this.body});

  final String title, body;

  @override
  State<_SignInDialog> createState() => _SignInDialogState();
}

class _SignInDialogState extends State<_SignInDialog> {
  bool _busy = false;

  Future<void> _go() async {
    setState(() => _busy = true);
    await ApiClient.instance.logout();
    if (mounted) apClose(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: SelectableText(widget.body),
      actions: [
        ApButton(
          label: trKey('settingsAccountReauthRelogin'),
          busy: _busy,
          onPressed: _go,
        ),
      ],
    ),
  );
}
