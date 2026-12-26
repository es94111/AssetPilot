import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n.dart';
import '../../../platform/private_screen.dart';
import '../../../ui/ui.dart';

/// 給程式看的文字用等寬字，l 和 1、O 和 0 才分得出來。
TextStyle codeStyle(BuildContext context) => ApType.body.copyWith(
  color: context.ap.text,
  fontFamily: 'monospace',
  fontFamilyFallback: const ['Menlo', 'Courier'],
);

/// 一段要帶走的文字加上複製按鈕。真的複製到才說「已複製」，沒有複製到時請人自己選。
class CopyField extends StatefulWidget {
  const CopyField({
    super.key,
    required this.label,
    required this.value,
    this.covered = false,
    this.private = false,
    this.solid = false,
    this.onResult,
  });

  final String label, value;

  /// 暫時蓋住內容，長度不變，畫面才不會跳。
  final bool covered;

  /// 這是密鑰，複製時要請系統不要把內容顯示出來。系統的選取選單會用一般的方式複製，
  /// 還能拿去搜尋或分享，所以不讓人選取，只能按「複製」。
  final bool private;

  /// 這是畫面上最該按的按鈕。
  final bool solid;
  final ValueChanged<bool>? onResult;

  @override
  State<CopyField> createState() => _CopyFieldState();
}

class _CopyFieldState extends State<CopyField> {
  bool? _copied;

  Future<void> _copy() async {
    bool done;
    try {
      widget.private
          ? await copyPrivate(widget.value)
          : await Clipboard.setData(ClipboardData(text: widget.value));
      done = true;
    } catch (_) {
      done = false;
    }
    if (!mounted) return;
    setState(() => _copied = done);
    widget.onResult?.call(done);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final copied = _copied ?? false;
    final word = trKey(copied ? 'uiApiCopied' : 'uiApiCopy');
    final icon = copied ? ApIcons.check : ApIcons.copy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Text(
            widget.label,
            style: ApType.body.copyWith(
              fontSize: 14,
              height: 20 / 14,
              fontWeight: FontWeight.w500,
              color: p.text2,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Semantics(
          label: widget.label,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: p.surface2,
              borderRadius: BorderRadius.circular(ApCorner.control),
            ),
            child: widget.private
                ? Text(
                    widget.covered ? '•' * widget.value.length : widget.value,
                    style: codeStyle(context),
                  )
                : SelectableText(widget.value, style: codeStyle(context)),
          ),
        ),
        if (_copied == false) ...[
          const SizedBox(height: 6),
          Semantics(
            liveRegion: true,
            child: Text(
              trKey(
                widget.private
                    ? 'uiAppApiSecretCopyFailed'
                    : 'uiAppApiCopyFailed',
              ),
              style: ApType.sub.copyWith(color: p.danger),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Semantics(
          container: true,
          button: true,
          liveRegion: copied,
          label: '$word：${widget.label}',
          excludeSemantics: true,
          onTap: _copy,
          child: widget.solid
              ? ApButton(label: word, icon: icon, onPressed: _copy)
              : ApButton.outline(label: word, icon: icon, onPressed: _copy),
        ),
      ],
    );
  }
}
