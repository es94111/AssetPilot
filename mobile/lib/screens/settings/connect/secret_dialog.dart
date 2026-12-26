import 'package:material_ui/material_ui.dart';

import '../../../l10n.dart';
import '../../../ledger_pages.dart';
import '../../../ui/ui.dart';
import 'connect_parts.dart';
import 'copy_field.dart';

/// 只顯示一次的權杖或密鑰。真的複製到，或自己確認存好了，才關得掉。
///
/// 內容只在這個視窗裡，不寫進任何地方，關掉就沒有了。
Future<void> showSecret(
  BuildContext context, {
  required String title,
  required String warning,
  required String label,
  required String value,
  Widget? extra,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => KeepOpen(
    child: _SecretDialog(
      title: title,
      warning: warning,
      label: label,
      value: value,
      extra: extra,
    ),
  ),
);

class _SecretDialog extends StatefulWidget {
  const _SecretDialog({
    required this.title,
    required this.warning,
    required this.label,
    required this.value,
    this.extra,
  });

  final String title, warning, label, value;
  final Widget? extra;

  @override
  State<_SecretDialog> createState() => _SecretDialogState();
}

class _SecretDialogState extends State<_SecretDialog>
    with WidgetsBindingObserver {
  bool _kept = false;

  /// 沒有複製到，或還沒存好就想離開：讓人自己確認已經抄下來。
  bool _ask = false;

  /// 離開 App 時先蓋住，切換 App 的縮圖才不會拍到。
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      setState(() => _covered = state != AppLifecycleState.resumed);

  void _copied(bool done) => setState(() {
    if (done) _kept = true;
    _ask = !done;
  });

  @override
  Widget build(BuildContext context) {
    final close = _kept ? () => apClose(context) : null;
    return PopScope(
      canPop: _kept,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(() => _ask = true);
      },
      child: Dialog(
        backgroundColor: context.ap.raised,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ApCorner.card),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Semantics(
                  header: true,
                  namesRoute: true,
                  child: Text(widget.title, style: ApType.section),
                ),
                Text(widget.warning, style: ApType.body),
                CopyField(
                  label: widget.label,
                  value: widget.value,
                  covered: _covered,
                  solid: !_kept,
                  onResult: _copied,
                ),
                if (_ask)
                  CheckRow(
                    trKey('uiApiKeptMyself'),
                    value: _kept,
                    onChanged: (kept) => setState(() => _kept = kept),
                  ),
                ?widget.extra,
                _kept
                    ? ApButton(label: trKey('uiApiKeptClose'), onPressed: close)
                    : ApButton.outline(
                        label: trKey('uiApiKeptClose'),
                        onPressed: close,
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
