import 'dart:io' show File;

import 'package:material_ui/material_ui.dart';

import '../../api/login_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_pages.dart';
import '../../platform/exchange_folder.dart';
import '../../platform/file_exchange.dart';
import '../../platform/private_screen.dart';
import '../../ui/ui.dart';
import '../add/plain_error.dart';
import 'account_safety.dart';
import 'confirm_dialog.dart';
import 'confirm_identity.dart';
import 'settings_notice.dart';
import 'settings_parts.dart' show bigText;

/// 產生復原碼：先確認是本人，換一批時說清楚舊的會失效，產生後只顯示這一次。
///
/// [onChanged] 在帳上的復原碼可能變了時呼叫，包含沒收到回應。
Future<void> makeRecoveryCodes(
  BuildContext context, {
  required CodeStatus? status,
  required VoidCallback onChanged,
}) async {
  // 產生的途中頁面可能被關掉，復原碼還是要讓人看到，所以放在最外層。
  final root = Navigator.of(context, rootNavigator: true).context;
  if (!await confirmIdentity(context) || !context.mounted) return;
  final left = status?.remaining ?? 0;
  List<String>? codes;
  await askAndRun(
    context,
    Confirmation(
      title: left > 0
          ? trKey('uiSettingsCodesAgainTitle')
          : trKey('uiSettingsCodesMake'),
      effects: [
        if (left > 0) trKey('uiSettingsCodesAgainOld', {'count': left}),
        trKey('uiSettingsCodesAgainNew'),
      ],
      action: left > 0
          ? trKey('uiSettingsCodesAgain')
          : trKey('uiSettingsCodesMake'),
      danger: left > 0,
      run: () async => codes = await ApiClient.instance.makeRecoveryCodes(),
      unsure: trKey('uiSettingsCodesUnsure'),
      onUnsure: onChanged,
    ),
  );
  if (codes == null) return;
  onChanged();
  if (!root.mounted) return;
  await showDialog<void>(
    context: root,
    barrierDismissible: false,
    builder: (_) => KeepOpen(
      child: PrivateScreen(
        builder: (_, covered) => _CodesDialog(codes!, covered: covered),
      ),
    ),
  );
}

enum _Kept { no, copied, saved }

/// 剛產生的復原碼。還沒複製也沒存成檔案時，關掉以前先問一次。
class _CodesDialog extends StatefulWidget {
  const _CodesDialog(this.codes, {required this.covered});

  final List<String> codes;

  /// 離開 App 時先蓋住，切換 App 的縮圖才不會拍到。
  final bool covered;

  @override
  State<_CodesDialog> createState() => _CodesDialogState();
}

class _CodesDialogState extends State<_CodesDialog> {
  _Kept _kept = _Kept.no;
  bool _asking = false;
  bool _saving = false;
  String? _problem;

  String get _text => '${widget.codes.join('\n')}\n';

  void _done(_Kept how) => setState(() {
    _kept = how;
    _asking = false;
    _problem = null;
  });

  Future<void> _copy() async {
    try {
      await copyPrivate(_text);
      if (mounted) _done(_Kept.copied);
    } catch (_) {
      if (mounted) setState(() => _problem = trKey('uiAppCodesCopyFailed'));
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _problem = null;
    });
    String? problem;
    var saved = false;
    try {
      // 暫存的檔案不管有沒有存成都會刪掉。
      final file = File('${(await ExchangeFolder.newPlace()).path}/codes');
      try {
        await file.writeAsString(_text, flush: true);
        saved = await FileExchange.instance.save(
          file,
          name: 'assetpilot-recovery-codes.txt',
          mime: 'text/plain',
        );
      } finally {
        await ExchangeFolder.remove(file);
      }
    } catch (error) {
      problem = error is FileTrouble
          ? plainError(error)
          : trKey('uiAppFileNoRoom');
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (saved) return _done(_Kept.saved);
    setState(() => _problem = problem);
  }

  void _leave() {
    if (_saving) return;
    if (_kept != _Kept.no || _asking) return apClose(context);
    setState(() => _asking = true);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final quiet = ApType.body.copyWith(color: p.text2);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _leave();
      },
      child: Dialog(
        backgroundColor: p.raised,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ApCorner.card),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          // 字放得很大時一起捲，按鈕才不會把復原碼擠掉。
          child: bigText(context)
              ? SingleChildScrollView(
                  child: Column(children: [_content(quiet), _actions()]),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Flexible(
                      child: SingleChildScrollView(child: _content(quiet)),
                    ),
                    Divider(height: 1, color: p.line),
                    _actions(),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _content(TextStyle quiet) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Semantics(
          header: true,
          namesRoute: true,
          child: Text(trKey('uiSettingsCodesShowTitle'), style: ApType.section),
        ),
        Text(trKey('uiSettingsCodesShowHint'), style: quiet),
        // 位置留著，回來時畫面才不會跳。
        Visibility.maintain(
          visible: !widget.covered,
          child: _CodeList(widget.codes),
        ),
        Text(trKey('uiSettingsCodesWhere'), style: quiet),
      ],
    ),
  );

  Widget _actions() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (_problem != null)
          SettingNotice(_problem!, kind: NoticeKind.bad, live: true)
        else if (_asking)
          SettingNotice(trKey('uiAppCodesWait'), live: true)
        else if (_kept != _Kept.no)
          SettingNotice(
            _kept == _Kept.copied
                ? trKey('uiSettingsCodesCopied')
                : trKey('uiAppCodesSaved'),
            kind: NoticeKind.good,
            live: true,
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ApButton.outline(
              label: trKey('uiSettingsCodesCopy'),
              icon: ApIcons.copy,
              onPressed: _saving ? null : _copy,
            ),
            ApButton.outline(
              label: trKey('uiAppCodesSave'),
              icon: ApIcons.download,
              busy: _saving,
              onPressed: _save,
            ),
          ],
        ),
        ApButton(
          label: _asking
              ? trKey('uiSettingsCodesCloseAnyway')
              : trKey('uiSettingsCodesDone'),
          large: true,
          onPressed: _saving ? null : _leave,
        ),
      ],
    ),
  );
}

/// 一列一組，前面有編號，抄寫時才不會漏。不能選取：系統的選單會用一般的方式複製，
/// 內容會出現在畫面角落，請人按「複製」。放不下時每行一樣多段，不會從一段中間斷開。
class _CodeList extends StatelessWidget {
  const _CodeList(this.codes);

  final List<String> codes;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    const digits = [FontFeature.tabularFigures()];
    final style = ApType.body.copyWith(
      color: p.text,
      fontWeight: FontWeight.w600,
      fontFeatures: digits,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: p.surface2,
        borderRadius: BorderRadius.circular(ApCorner.control),
      ),
      child: Column(
        children: [
          for (final (index, code) in codes.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: SizedBox(
                      width: MediaQuery.textScalerOf(context).scale(26),
                      child: Text(
                        '${index + 1}',
                        style: ApType.body.copyWith(
                          color: p.text2,
                          fontFeatures: digits,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) => Text(
                        _lines(context, code, style, box.maxWidth),
                        key: ValueKey(code),
                        semanticsLabel: code,
                        style: style,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 一行放 8、4、2 或 1 段，取放得下的最多。
  static String _lines(
    BuildContext context,
    String code,
    TextStyle style,
    double width,
  ) {
    final parts = code.split('-');
    for (var size = parts.length; size > 1; size = (size / 2).ceil()) {
      final lines = [
        for (var i = 0; i < parts.length; i += size)
          parts.skip(i).take(size).join('-'),
      ].join('-\n');
      final painter = TextPainter(
        text: TextSpan(
          text: lines,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final fits = painter.width + 4 <= width; // 游標也要一點寬度
      painter.dispose();
      if (fits) return lines;
    }
    return parts.join('-\n');
  }
}
