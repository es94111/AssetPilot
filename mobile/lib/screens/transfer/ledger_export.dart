import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_pages.dart';
import '../../ui/ui.dart';
import '../ledger_title.dart' show LedgerName;
import '../settings/settings_parts.dart';
import 'bundle_panel.dart' show BundleDownload, bundleNotes;
import 'export_model.dart';
import 'export_panel.dart';
import 'transfer_parts.dart';

/// 刪除共用帳本以前，把那一本匯出或整本下載下來。內容只屬於 [ledgerId]，
/// 和現在用的是哪一本無關。
class LedgerExport extends StatefulWidget {
  const LedgerExport({super.key, required this.ledgerId});

  final String ledgerId;

  @override
  State<LedgerExport> createState() => _LedgerExportState();
}

class _LedgerExportState extends State<LedgerExport> {
  final _exports = ExportModel();
  late final _download = BundleDownload(ledgerId: widget.ledgerId);

  @override
  void dispose() {
    _exports.dispose();
    _download.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KeepOpen(
    child: ApScaffold(
      title: trKey('uiShellTabsTransfer'),
      body: SettingsBody(
        first: [
          LedgerName(
            ledgerId: widget.ledgerId,
            builder: (_, name) => SettingNotice(
              trKey('uiAppTransferOnlyLedger', {
                'ledger': name ?? trKey('uiAppLedgerShared'),
              }),
              kind: NoticeKind.info,
            ),
          ),
          ListenableBuilder(
            listenable: _download,
            builder: (_, _) => SettingGroup(
              title: trKey('uiAppTransferLedgerBundle'),
              hint: trKey('uiAppTransferLedgerBundleHint'),
              foot: [
                const SizedBox.shrink(), // 和上面的說明隔開
                SizedBox(
                  width: double.infinity,
                  child: ApButton.outline(
                    label: trKey('uiAppTransferLedgerBundleGet'),
                    icon: ApIcons.download,
                    busy: _download.busy,
                    onPressed: _download.start,
                  ),
                ),
                ...bundleNotes(_download),
                PartLines([trKey('uiAppTransferLedgerBundleNot')]),
              ],
            ),
          ),
        ],
        second: [ExportPanel(model: _exports, ledgerId: widget.ledgerId)],
      ),
    ),
  );
}
