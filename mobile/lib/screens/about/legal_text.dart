import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../generated/legal_texts.dart';
import '../../ui/ui.dart';
import 'open_link.dart';

/// 長文章的行距比一般介面大。
final legalType = ApType.row.copyWith(
  height: 28 / 16,
  fontWeight: FontWeight.w400,
);

final _mail = RegExp(r'[\w.+-]+@[\w-]+(?:\.[\w-]+)+');

/// 一段文字，裡面的信箱按下去可以寫信。
class MailText extends StatefulWidget {
  const MailText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  State<MailText> createState() => _MailTextState();
}

class _MailTextState extends State<MailText> {
  late final _taps = {
    for (final match in _mail.allMatches(widget.text))
      match[0]!: TapGestureRecognizer()
        ..onTap = () => openMail(context, match[0]!),
  };

  @override
  void dispose() {
    for (final tap in _taps.values) {
      tap.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_taps.isEmpty) return Text(widget.text, style: widget.style);
    final link = TextStyle(
      color: context.ap.accentText,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
      decorationColor: context.ap.accentText,
    );
    final spans = <TextSpan>[];
    widget.text.splitMapJoin(
      _mail,
      onMatch: (match) {
        spans.add(
          TextSpan(text: match[0], style: link, recognizer: _taps[match[0]]),
        );
        return '';
      },
      onNonMatch: (text) {
        spans.add(TextSpan(text: text));
        return '';
      },
    );
    return Text.rich(TextSpan(children: spans), style: widget.style);
  }
}

/// 條款裡的一段：小標題、內文、清單、說明或警告。
class LegalBlockView extends StatelessWidget {
  const LegalBlockView(this.block, {super.key});

  final LegalBlock block;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final quiet = legalType.copyWith(color: p.text2);
    return switch (block.type) {
      'h3' => Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Semantics(
          header: true,
          child: Text(block.text, style: ApType.section),
        ),
      ),
      'ul' => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            for (final item in block.items)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 複製文字時不要帶著圓點。
                  SelectionContainer.disabled(
                    child: ExcludeSemantics(child: Text('•　', style: quiet)),
                  ),
                  Expanded(child: MailText(item, style: quiet)),
                ],
              ),
          ],
        ),
      ),
      'note' || 'warning' => _notice(context, warning: block.type != 'note'),
      _ => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: MailText(block.text, style: quiet),
      ),
    };
  }

  Widget _notice(BuildContext context, {required bool warning}) {
    final p = context.ap;
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: warning ? p.warnSoft : p.surface2,
        borderRadius: BorderRadius.circular(ApCorner.control),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Icon(
              warning ? ApIcons.triangleAlert : ApIcons.info,
              size: 20,
              color: warning ? p.warn : p.text2,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: MailText(
              block.text,
              style: legalType.copyWith(color: p.text),
            ),
          ),
        ],
      ),
    );
  }
}
