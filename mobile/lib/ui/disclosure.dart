import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import 'icons.dart';
import 'motion.dart';
import 'palette.dart';

/// 按一下才展開的內容。開或關由外面記住，捲出畫面再回來時不會變。
class ApDisclosure extends StatelessWidget {
  const ApDisclosure({
    super.key,
    required this.title,
    this.hint,
    required this.open,
    required this.onChanged,
    required this.child,
  });

  final String title;

  /// 標題右邊的補充，例如金額。
  final Widget? hint;
  final bool open;
  final ValueChanged<bool> onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final stacked = MediaQuery.textScalerOf(context).scale(16) >= 22;
    final name = Text(
      title,
      style: ApType.body.copyWith(fontWeight: FontWeight.w600),
    );
    final note = hint == null
        ? null
        : DefaultTextStyle.merge(
            style: ApType.body.copyWith(color: p.text2),
            child: hint!,
          );
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ApCorner.control),
        side: BorderSide(color: p.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Semantics(
              button: true,
              expanded: open,
              child: InkWell(
                onTap: () => onChanged(!open),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: ApLayout.touch),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: stacked && note != null
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [name, note],
                                )
                              : name,
                        ),
                        if (!stacked && note != null) ...[
                          const SizedBox(width: 12),
                          note,
                        ],
                        const SizedBox(width: 8),
                        AnimatedRotation(
                          turns: open ? .5 : 0,
                          duration: apTime(context, ApTime.expand),
                          child: Icon(
                            ApIcons.chevronDown,
                            size: 18,
                            color: p.text2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          ApExpand(
            open: open,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Divider(height: 1, color: p.line),
                child,
              ],
            ),
          ),
        ],
      ),
    );
  }
}
