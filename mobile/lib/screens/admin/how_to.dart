import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';

/// 要到主機上設定的步驟，平常收起來。[names] 是要照抄的變數名稱與指令，長按可以複製。
class HowTo extends StatefulWidget {
  const HowTo(this.text, {super.key, this.title, this.names = const []});

  final String text;
  final String? title;
  final List<String> names;

  @override
  State<HowTo> createState() => _HowToState();
}

class _HowToState extends State<HowTo> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MergeSemantics(
          child: Semantics(
            button: true,
            expanded: _open,
            child: InkWell(
              onTap: () => setState(() => _open = !_open),
              borderRadius: BorderRadius.circular(ApCorner.control),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: ApLayout.touch),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.title ?? trKey('uiAdminHowTo'),
                        style: ApType.row.copyWith(color: p.accentText),
                      ),
                    ),
                    Icon(
                      _open ? ApIcons.chevronUp : ApIcons.chevronDown,
                      size: 18,
                      color: p.text2,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_open) ...[
          Text(widget.text, style: ApType.body.copyWith(color: p.text2)),
          for (final name in widget.names)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: p.surface2,
                borderRadius: BorderRadius.circular(ApCorner.control),
              ),
              child: SelectableText(name, style: ApType.body),
            ),
        ],
      ],
    );
  }
}
