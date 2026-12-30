import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import '../reports/report_words.dart' show shortDay;

/// `12/1–12/31`；只知道一邊時留空另一邊。
String periodText(String from, String to, String today) => from == to
    ? shortDay(from, today)
    : '${from.isEmpty ? '' : shortDay(from, today)}–'
          '${to.isEmpty ? '' : shortDay(to, today)}';

/// 按標題才打開的一段。放進清單後捲走再回來，裡面打到一半的字還在。
class ReconcileFold extends StatefulWidget {
  const ReconcileFold({
    super.key,
    required this.title,
    this.hint,
    required this.open,
    required this.onToggle,
    required this.child,
  });

  final String title;
  final String? hint;
  final bool open;
  final VoidCallback onToggle;
  final Widget child;

  @override
  State<ReconcileFold> createState() => _ReconcileFoldState();
}

class _ReconcileFoldState extends State<ReconcileFold>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = context.ap;
    final still = MediaQuery.disableAnimationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Semantics(
            button: true,
            expanded: widget.open,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: widget.onToggle,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 56),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(widget.title, style: ApType.row),
                            if (widget.hint case final hint?)
                              Text(
                                hint,
                                style: ApType.sub.copyWith(color: p.text2),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      AnimatedRotation(
                        turns: widget.open ? .5 : 0,
                        duration: still ? Duration.zero : ApTime.expand,
                        child: Icon(
                          ApIcons.chevronDown,
                          size: 20,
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
        ApExpand(open: widget.open, child: widget.child),
      ],
    );
  }
}
