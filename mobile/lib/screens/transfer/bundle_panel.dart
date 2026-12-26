import 'package:material_ui/material_ui.dart';

import '../../api/transfer_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../platform/file_exchange.dart';
import '../../ui/ui.dart';
import '../settings/settings_parts.dart';
import 'bundle_job.dart';
import 'export_model.dart' show downloadAndSave, downloadError;
import 'tracked_job.dart';
import 'transfer_parts.dart';

/// 下載資料包。[ledgerId] 有值時是那本共用帳本的，沒有就是自己的。
class BundleDownload extends ChangeNotifier {
  BundleDownload({this.ledgerId});

  final String? ledgerId;
  bool busy = false;

  /// 已經收到幾 MB。
  int received = 0;
  ({bool good, String text})? outcome;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  void clear() {
    outcome = null;
    _tell();
  }

  Future<void> start() async {
    if (busy) return;
    busy = true;
    received = 0;
    outcome = null;
    _tell();
    try {
      final saved = await downloadAndSave(
        () => ApiClient.instance.dataBundle(
          ledgerId: ledgerId,
          onProgress: (bytes, _) {
            if (bytes >> 20 == received) return;
            received = bytes >> 20;
            _tell();
          },
        ),
      );
      if (saved) {
        outcome = (good: true, text: trKey('uiTransferBundleDownloaded'));
      }
    } catch (error) {
      outcome = (
        good: false,
        text: downloadError(error, trKey('uiTransferBundleDownloadFailed')),
      );
    }
    busy = false;
    _tell();
  }
}

/// 正在打包、下載了多少，和最後的結果。
List<Widget> _downloadNotes(BundleDownload download) => [
  if (download.busy)
    SettingNotice(
      [
        trKey('uiTransferBundlePacking'),
        if (download.received > 0)
          trKey('uiAppTransferBundleGot', {'done': download.received}),
      ].join('\n'),
      kind: NoticeKind.info,
      live: download.received == 0,
    ),
  if (download.outcome case final outcome?)
    SettingNotice(
      outcome.text,
      kind: outcome.good ? NoticeKind.good : NoticeKind.bad,
      live: true,
    ),
];

/// 個人資料包：把自己的資料和照片裝成一個檔案，可以搬到另一台伺服器。還原只補回缺少的。
class BundlePanel extends StatelessWidget {
  const BundlePanel({super.key, required this.download, required this.user});

  final BundleDownload download;

  /// 現在登入的人，還沒讀到時是 null。
  final String? user;

  Future<void> _restore(BuildContext context) async {
    final PickedFile? file;
    try {
      file = await FileExchange.instance.pick(extensions: const ['zip']);
    } catch (_) {
      if (context.mounted) _refuse(context, 'uiTransferImportUnreadable');
      return;
    }
    if (file == null) return;
    if (!context.mounted) return file.discard();
    if (file.size == 0 || file.size > BundleJob.maxBytes) {
      _refuse(
        context,
        file.size == 0
            ? 'uiTransferImportUnreadable'
            : 'uiAppTransferBundleTooLarge',
      );
      return file.discard();
    }
    final go = await apConfirm(
      context,
      title: trKey('uiTransferBundleAsk'),
      message: trKey('uiTransferBundleAskHint', {'name': file.name}),
      confirmLabel: trKey('uiTransferBundleAskYes'),
    );
    if (!go) return file.discard();
    download.clear();
    await BundleJob.instance.restore(file, user: user);
  }

  void _refuse(BuildContext context, String key) => apToast(
    context,
    key == 'uiAppTransferBundleTooLarge'
        ? trKey('uiAppTransferBundleTooLarge')
        : trKey('uiTransferImportUnreadable'),
    kind: ApToastKind.error,
  );

  @override
  Widget build(BuildContext context) {
    final job = BundleJob.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([download, job]),
      builder: (context, _) {
        final busy = download.busy || job.busy;
        return SettingGroup(
          title: trKey('uiTransferBundleTitle'),
          hint: trKey('uiTransferBundleHint'),
          foot: [
            const SizedBox.shrink(),
            EffectList([
              trKey('uiTransferBundleInside'),
              trKey('uiTransferBundleOutside'),
            ]),
            Text(
              trKey('uiTransferBundleMerge'),
              style: ApType.body.copyWith(fontWeight: FontWeight.w600),
            ),
            SizedBox(
              width: double.infinity,
              child: ApButton.outline(
                label: trKey('uiTransferBundleDownload'),
                icon: ApIcons.download,
                busy: download.busy,
                onPressed: busy
                    ? null
                    : () {
                        job.clear();
                        download.start();
                      },
              ),
            ),
            SizedBox(
              width: double.infinity,
              child: ApButton.outline(
                label: trKey('uiTransferBundleRestore'),
                icon: ApIcons.upload,
                busy: job.busy,
                onPressed: busy ? null : () => _restore(context),
              ),
            ),
            ..._downloadNotes(download),
            ..._jobNotes(job),
          ],
        );
      },
    );
  }

  List<Widget> _jobNotes(BundleJob job) => [
    if (job.phase == JobPhase.sending)
      SettingNotice(
        [
          trKey('uiAppTransferBundleRestoring'),
          if (job.total > 0)
            job.sent < job.total
                ? trKey('uiAppTransferBundleSent', {
                    'done': _mb(job.sent),
                    'total': _mb(job.total),
                  })
                : trKey('uiAppTransferBundleArrived'),
        ].join('\n'),
        kind: NoticeKind.info,
        live: job.total == 0,
      ),
    if (job.phase == JobPhase.checking)
      SettingNotice(trKey('uiAppTransferChecking'), live: true),
    if (job.phase == JobPhase.unknown)
      SettingNotice(
        job.message,
        live: true,
        action: job.canCheckAgain
            ? ApButton.outline(
                label: trKey('uiAppTransferCheckAgain'),
                onPressed: job.checkAgain,
              )
            : null,
      ),
    if (job.phase == JobPhase.failed)
      SettingNotice(job.message, kind: NoticeKind.bad, live: true),
    if (job.result case final reply?) ...[
      SettingNotice(reply.text, kind: NoticeKind.good, live: true),
      if (reply.photosLost > 0)
        SettingNotice(
          trKey('uiAppTransferBundlePhotos', {'count': reply.photosLost}),
          live: true,
        ),
    ],
  ];

  static String _mb(int bytes) => (bytes / (1 << 20)).toStringAsFixed(1);
}

/// 刪除共用帳本以前，把整本的資料和照片下載下來。
class LedgerBundlePanel extends StatelessWidget {
  const LedgerBundlePanel({super.key, required this.download});

  final BundleDownload download;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: download,
    builder: (context, _) => SettingGroup(
      title: trKey('uiAppTransferLedgerBundle'),
      hint: trKey('uiAppTransferLedgerBundleHint'),
      foot: [
        const SizedBox.shrink(),
        SizedBox(
          width: double.infinity,
          child: ApButton.outline(
            label: trKey('uiAppTransferLedgerBundleGet'),
            icon: ApIcons.download,
            busy: download.busy,
            onPressed: download.start,
          ),
        ),
        ..._downloadNotes(download),
        PartLines([trKey('uiTransferBundleOutside')]),
      ],
    ),
  );
}
