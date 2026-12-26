import 'package:material_ui/material_ui.dart';

import '../../api/admin_security_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/confirm_dialog.dart';
import '../settings/settings_act.dart';
import '../settings/settings_parts.dart';
import 'security_parts.dart';

/// 貼上、還沒送出的憑證與私鑰。放在頁面上，離開前才知道要不要問。
class CertDraft extends ChangeNotifier {
  CertDraft() {
    for (final part in [cert, key, act]) {
      part.addListener(notifyListeners);
    }
  }

  final cert = TextEditingController();
  final key = SecretController();
  final act = Act();

  bool get busy => act.busy;
  bool get isEmpty => cert.text.trim().isEmpty && key.text.trim().isEmpty;

  void clear() {
    cert.clear();
    key.clear();
  }

  @override
  void dispose() {
    cert.dispose();
    key.dispose();
    act.dispose();
    super.dispose();
  }
}

/// 畫出來和報讀的都是圓點。用一般的密碼欄位會把換行去掉，貼上的私鑰就壞了。
class SecretController extends TextEditingController {
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) => TextSpan(style: style, text: text.replaceAll(RegExp(r'[^\n]'), '•'));
}

/// 貼上憑證。私鑰貼上後只送出一次，不會再顯示。只貼其中一個時，另一個沿用已經放著的。
class CertDeploy extends StatelessWidget {
  const CertDeploy({
    super.key,
    this.pair = false,
    required this.draft,
    required this.hasCert,
    this.hasKey = false,
    required this.onStart,
    required this.onDone,
    required this.onUnsure,
  });

  /// 憑證和私鑰一起，否則只有根憑證。
  final bool pair;
  final CertDraft draft;

  /// 伺服器上已經有的，會被蓋掉，所以換之前要再問一次。
  final bool hasCert, hasKey;
  final VoidCallback onStart, onDone, onUnsure;

  Future<void> _submit(BuildContext context) async {
    final cert = draft.cert.text, key = draft.key.text;
    final newCert = cert.trim().isNotEmpty, newKey = key.trim().isNotEmpty;
    draft.act.clear();
    onStart();
    Future<void> send() => withIdentity(
      context,
      () => pair
          ? ApiClient.instance.adminDeployCert(
              cert: newCert ? cert : null,
              key: newKey ? key : null,
            )
          : ApiClient.instance.adminDeployCa(cert),
    );
    final replaced = [
      if (newCert && hasCert)
        trKey(pair ? 'uiAdminCertsCert' : 'uiAdminCertsCa'),
      if (newKey && hasKey) trKey('uiAdminCertsKey'),
    ];
    final done = replaced.isEmpty
        ? await draft.act.run(
            send,
            unsure: trKey('uiAdminActUnsure'),
            onUnsure: onUnsure,
          )
        // 失敗的原因寫在視窗裡，所以直接在裡面送出。
        : await askAndRun(
            context,
            Confirmation(
              title: trKey('uiAppAdminCertsReplaceAsk'),
              name: replaced.join('、'),
              effects: [
                trKey('uiAppAdminCertsReplaceOld'),
                if (pair) trKey('uiAppAdminCertsReplaceCheck'),
                trKey('uiAdminCertsRestart'),
              ],
              action: trKey('uiAdminCertsDeploy'),
              run: send,
              unsure: trKey('uiAdminActUnsure'),
              onUnsure: onUnsure,
            ),
          );
    if (!done || !context.mounted) return;
    draft.clear();
    onDone();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (context, _) => Fold(
      title: trKey(pair ? 'uiAdminCertsPaste' : 'uiAdminCertsPasteCa'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          _PemField(
            label: trKey(pair ? 'uiAdminCertsCert' : 'uiAdminCertsCa'),
            hint: '-----BEGIN CERTIFICATE-----',
            controller: draft.cert,
            enabled: !draft.busy,
          ),
          if (pair)
            _PemField(
              label: trKey('uiAdminCertsKey'),
              helper:
                  '${trKey('uiAdminCertsKeyHint')}'
                  '${trKey('uiAppAdminCertsMasked')}',
              hint: '-----BEGIN PRIVATE KEY-----',
              controller: draft.key,
              enabled: !draft.busy,
              secret: true,
            ),
          if (draft.act.problem case final problem?) ProblemNotice(problem),
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ApButton(
                label: trKey('uiAdminCertsDeploy'),
                busy: draft.busy,
                onPressed: draft.isEmpty ? null : () => _submit(context),
              ),
              Text(
                trKey('uiAdminCertsRestart'),
                style: ApType.sub.copyWith(color: context.ap.text2),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// 貼上憑證或私鑰的大格子。鍵盤不能自動改字、學習內容，也不能把連字號換成破折號。
class _PemField extends StatelessWidget {
  const _PemField({
    required this.label,
    this.helper,
    required this.hint,
    required this.controller,
    required this.enabled,
    this.secret = false,
  });

  final String label, hint;
  final String? helper;
  final TextEditingController controller;
  final bool enabled, secret;

  /// 私鑰的選單只留貼上與全選，不能複製出去，也不會送去查詢或翻譯。
  static Widget _menu(BuildContext context, EditableTextState field) =>
      AdaptiveTextSelectionToolbar.buttonItems(
        anchors: field.contextMenuAnchors,
        buttonItems: [
          for (final item in field.contextMenuButtonItems)
            if (item.type == ContextMenuButtonType.paste ||
                item.type == ContextMenuButtonType.selectAll)
              item,
        ],
      );

  @override
  Widget build(BuildContext context) => ApFieldFrame(
    label: label,
    helper: helper,
    child: TextField(
      controller: controller,
      enabled: enabled,
      minLines: 4,
      maxLines: 4,
      keyboardType: TextInputType.multiline,
      textCapitalization: TextCapitalization.none,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      contextMenuBuilder: secret
          ? _menu
          : (context, field) => AdaptiveTextSelectionToolbar.editableText(
              editableTextState: field,
            ),
      style: ApType.sub.copyWith(color: context.ap.text),
      decoration: InputDecoration(
        hintText: hint,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
    ),
  );
}
