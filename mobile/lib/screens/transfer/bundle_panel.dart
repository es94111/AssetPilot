import 'package:material_ui/material_ui.dart';

import '../../api/transfer_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../platform/file_exchange.dart';
import '../../ui/ui.dart';
import '../add/plain_error.dart';
import '../settings/settings_parts.dart';
import 'bundle_job.dart';
import 'export_model.dart' show downloadAndSave, downloadError;
import 'tracked_job.dart';
import 'import_draft.dart' show hasExtension;

/// 下載資料包。[ledgerId] 有值時是那本共用帳本的，沒有就是自己的。
class BundleDownload extends ChangeNotifier {
  BundleDownload({this.ledgerId});

  final String? ledgerId;
  bool busy = false;

  /// 已經收到幾 MB。
  int received = 0;
  ({bool good, String text})? outcome;

  /// 存好了，但少了照片，或大到伺服器補回時不收。
  List<String> warnings = const [];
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
    warnings = const [];
    _tell();
  }

  Future<void> start() async {
    if (busy) return;
    busy = true;
    received = 0;
    outcome = null;
    warnings = const [];
    var missing = 0, size = 0;
    _tell();
    try {
      final saved = await downloadAndSave(
        ApiClient.instance.dataBundle(
          ledgerId: ledgerId,
          onMissingPhotos: (count) => missing = count,
          onProgress: (bytes, _) {
            size = bytes;
            if (bytes >> 20 == received) return;
            received = bytes >> 20;
            _tell();
          },
        ),
      );
      if (saved) {
        outcome = (good: true, text: trKey('uiTransferBundleDownloaded'));
        warnings = [
          if (missing > 0)
            trKey('uiTransferBundleNoPhotos', {'count': missing}),
          if (size > BundleJob.maxBytes) trKey('uiTransferBundleOversize'),
        ];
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
List<Widget> bundleNotes(BundleDownload download) => [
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
  for (final text in download.warnings) SettingNotice(text, live: true),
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
    } catch (error) {
      if (context.mounted) _refuse(context, plainError(error));
      return;
    }
    if (file == null) return;
    if (!context.mounted) return file.discard();
    final problem = !hasExtension(file.name, const ['zip'])
        ? trKey('uiAppTransferBundleNotZip')
        : file.size == 0
        ? trKey('uiTransferImportUnreadable')
        : file.size > BundleJob.maxBytes
        ? trKey('uiTransferBundleTooLarge')
        : null;
    if (problem != null) {
      _refuse(context, problem);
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

  void _refuse(BuildContext context, String problem) =>
      apToast(context, problem, kind: ApToastKind.error);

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
            const SizedBox.shrink(), // 和上面的說明隔開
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
            ...bundleNotes(download),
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
          trKey('uiTransferBundlePhotos', {'count': reply.photosLost}),
          live: true,
        ),
    ],
  ];

  static String _mb(int bytes) => (bytes / (1 << 20)).toStringAsFixed(1);
}
