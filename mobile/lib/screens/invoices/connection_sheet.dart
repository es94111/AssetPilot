import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../api/invoices_api.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/confirm_dialog.dart';
import '../settings/edit_sheet.dart';
import '../settings/settings_notice.dart';
import 'allocation.dart';
import 'invoice_models.dart';
import 'invoice_words.dart';
import 'invoices_store.dart';

/// 發票存摺的連線，和新發票預設怎麼分攤。平常用不到，收在右上角的按鈕裡。
Future<void> openInvoiceSettings(BuildContext context, InvoicesStore store) {
  if (store.settings == null) unawaited(store.loadSettings());
  return openSheet<void>(
    context,
    (_) => ListenableBuilder(
      listenable: store,
      builder: (_, _) => switch (store.settings) {
        final settings? => _ConnectionForm(
          page: context,
          store: store,
          settings: settings,
        ),
        null => _Waiting(store),
      },
    ),
    keep: false,
  );
}

class _Waiting extends StatelessWidget {
  const _Waiting(this.store);

  final InvoicesStore store;

  @override
  Widget build(BuildContext context) => ApSheet(
    title: trKey('uiInvoicesSettingsTitle'),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: store.settingsFailed
          ? UnreadNotice(
              trKey('uiInvoicesSettingsLoadFailed'),
              onRetry: store.loadSettings,
            )
          : const ApSkeleton(
              child: Column(
                spacing: 16,
                children: [
                  ApBone(height: 48, radius: ApCorner.control),
                  ApBone(height: 48, radius: ApCorner.control),
                ],
              ),
            ),
    ),
  );
}

class _ConnectionForm extends StatefulWidget {
  const _ConnectionForm({
    required this.page,
    required this.store,
    required this.settings,
  });

  final BuildContext page;
  final InvoicesStore store;
  final InvoiceSettings settings;

  @override
  State<_ConnectionForm> createState() => _ConnectionFormState();
}

class _ConnectionFormState extends State<_ConnectionForm> {
  /// 只留在這個輸入框裡，關掉面板就不見。
  final _token = TextEditingController();
  late String _method = widget.settings.allocationMethod;

  InvoicesStore get _store => widget.store;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  void _reload() => unawaited(_store.loadSettings());

  Future<void> _save() async {
    final token = _token.text.trim();
    try {
      await sendChange(
        () => _store.run(
          () => ApiClient.instance.saveInvoiceSettings(
            _method,
            token: token.isEmpty ? null : token,
          ),
        ),
      );
    } catch (_) {
      _reload();
      rethrow;
    }
  }

  void _saved() {
    _reload();
    _say(trKey('uiInvoicesSettingsSaved'));
  }

  void _say(String text) {
    if (widget.page.mounted) apToast(widget.page, text);
  }

  Future<void> _disconnect() async {
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiInvoicesSettingsDisconnectAsk'),
        effects: [trKey('uiInvoicesSettingsDisconnectHint')],
        action: trKey('uiInvoicesSettingsDisconnect'),
        run: () =>
            sendChange(() => _store.run(ApiClient.instance.disconnectInvoices)),
        unsure: trKey('uiInvoicesSettingsUnsure'),
        onUnsure: _reload,
      ),
    );
    if (!done) return;
    if (mounted) apClose(context);
    _reload();
    _say(trKey('uiInvoicesSettingsDisconnected'));
  }

  @override
  Widget build(BuildContext context) {
    final (:configured, :connected, allocationMethod: _) = widget.settings;
    final token = trKey('uiInvoicesSettingsToken');
    return EditSheet(
      page: widget.page,
      title: trKey('uiInvoicesSettingsTitle'),
      submitLabel: trKey('uiInvoicesSettingsSave'),
      save: _save,
      onSaved: _saved,
      unsure: trKey('uiInvoicesSettingsUnsure'),
      foot: [
        if (connected)
          ApButton.text(
            label: trKey('uiInvoicesSettingsDisconnect'),
            onPressed: _disconnect,
          ),
      ],
      children: [
        if (!configured)
          SettingNotice(
            trKey('uiInvoicesSettingsServerHint'),
            title: trKey('uiInvoicesSettingsServerTitle'),
            kind: NoticeKind.info,
          ),
        ApField(
          label: connected ? '$token（${trKey('uiCoreOptional')}）' : token,
          controller: _token,
          enabled: configured,
          obscureText: true,
          hint: trKey(
            connected
                ? 'uiInvoicesSettingsTokenSaved'
                : 'uiInvoicesSettingsTokenPlaceholder',
          ),
          helper: trKey(
            connected
                ? 'uiInvoicesSettingsTokenKeep'
                : 'uiInvoicesSettingsTokenHint',
          ),
        ),
        ApFieldFrame(
          label: trKey('uiInvoicesSettingsMethod'),
          helper: allocationHint(_method),
          child: ApSegmented(
            options: allocationMethods(),
            value: _method,
            onChanged: (value) => setState(() => _method = value),
          ),
        ),
      ],
    );
  }
}
