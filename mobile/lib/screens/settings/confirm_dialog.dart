import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_pages.dart';
import '../../ui/ui.dart';
import 'settings_act.dart';
import 'settings_parts.dart';

/// 動手前要說清楚的事。
class Confirmation {
  const Confirmation({
    required this.title,
    this.name,
    this.detail,
    this.effects = const [],
    this.blocked,
    this.word,
    this.wordLabel,
    this.wordHint,
    this.keyboard,
    this.extra,
    required this.action,
    this.danger = true,
    required this.run,
    this.unsure,
    this.onUnsure,
  });

  final String title;

  /// 是哪一個：裝置、成員、邀請。
  final String? name, detail;

  /// 按下去會怎樣、不會怎樣。
  final List<String> effects;

  /// 現在不能做的原因。有值時只能關掉。
  final String? blocked;

  /// 要打出一樣的字才能按。大小寫不同也算。
  final String? word;
  final String? wordLabel, wordHint;
  final TextInputType? keyboard;

  /// 打字欄位上面的內容，例如「先下載備份」。
  final Widget? extra;

  /// 按鈕的文字，寫要做的事，不寫「確認」。
  final String action;
  final bool danger;
  final Future<void> Function() run;

  /// 沒收到回應時說什麼。
  final String? unsure;
  final VoidCallback? onUnsure;
}

/// 先說清楚會影響什麼，按下按鈕後在同一個視窗裡做完。做成了才回傳 true。
///
/// 做的時候不能關掉。失敗時留在原地說原因，可以再試一次。
Future<bool> askAndRun(BuildContext context, Confirmation item) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => KeepOpen(child: _ConfirmDialog(item)),
    ) ??
    false;

class _ConfirmDialog extends StatefulWidget {
  const _ConfirmDialog(this.item);

  final Confirmation item;

  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<_ConfirmDialog> {
  final _act = Act();
  final _typed = TextEditingController();

  @override
  void dispose() {
    _act.dispose();
    _typed.dispose();
    super.dispose();
  }

  bool get _ready {
    final word = widget.item.word;
    return word == null ||
        _typed.text.trim().toLowerCase() == word.trim().toLowerCase();
  }

  Future<void> _go() async {
    if (!_ready || _act.busy) return;
    if (widget.item.danger) apHaptic(ApHaptic.deleted);
    FocusScope.of(context).unfocus();
    final done = await _act.run(
      widget.item.run,
      unsure: widget.item.unsure,
      onUnsure: widget.item.onUnsure,
    );
    // 刪除帳號後 App 會自己回到登入頁，這個視窗已經不在最上面，不能再關一次。
    if (done && mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_act, _typed]),
    builder: (context, _) {
      final p = context.ap;
      final item = widget.item;
      final busy = _act.busy;
      return PopScope(
        canPop: !busy,
        child: Dialog(
          backgroundColor: p.raised,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ApCorner.card),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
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
                    child: Text(item.title, style: ApType.section),
                  ),
                  if (item.name != null)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name!,
                          style: ApType.row.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (item.detail != null)
                          Text(
                            item.detail!,
                            style: ApType.body.copyWith(color: p.text2),
                          ),
                      ],
                    ),
                  if (item.blocked != null)
                    SettingNotice(item.blocked!)
                  else ...[
                    if (item.effects.isNotEmpty) EffectList(item.effects),
                    ?item.extra,
                    if (item.word != null)
                      ApField(
                        label: item.wordLabel ?? item.word!,
                        controller: _typed,
                        enabled: !busy,
                        helper: item.wordHint,
                        keyboardType: item.keyboard,
                      ),
                    if (_act.problem != null) ProblemNotice(_act.problem!),
                  ],
                  const SizedBox(height: 4),
                  OverflowBar(
                    alignment: MainAxisAlignment.end,
                    overflowAlignment: OverflowBarAlignment.end,
                    overflowDirection: VerticalDirection.up,
                    spacing: 8,
                    overflowSpacing: 4,
                    children: [
                      ApButton.text(
                        label: trKey(
                          item.blocked == null
                              ? 'uiSettingsNotNow'
                              : 'commonClose',
                        ),
                        onPressed: busy ? null : () => Navigator.pop(context),
                      ),
                      if (item.blocked == null)
                        item.danger
                            ? ApButton.dangerSolid(
                                label: item.action,
                                busy: busy,
                                onPressed: _ready ? _go : null,
                              )
                            : ApButton(
                                label: item.action,
                                busy: busy,
                                onPressed: _ready ? _go : null,
                              ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
