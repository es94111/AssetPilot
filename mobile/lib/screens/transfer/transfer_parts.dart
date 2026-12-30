import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';

/// 按標題才展開的一段內容。
class Fold extends StatefulWidget {
  const Fold({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  State<Fold> createState() => _FoldState();
}

class _FoldState extends State<Fold> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TransferRow(
        title: widget.title,
        icon: _open ? ApIcons.chevronUp : ApIcons.chevronDown,
        expanded: _open,
        onTap: () => setState(() => _open = !_open),
      ),
      ApExpand(
        open: _open,
        child: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: widget.child,
        ),
      ),
    ],
  );
}

/// 有邊線、整塊都能按的一列。
class TransferRow extends StatelessWidget {
  const TransferRow({
    super.key,
    required this.title,
    this.hint,
    this.icon = ApIcons.chevronRight,
    this.expanded,
    required this.onTap,
  });

  final String title;
  final String? hint;
  final IconData icon;

  /// 會展開的才給。
  final bool? expanded;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return MergeSemantics(
      child: Semantics(
        button: true,
        expanded: expanded,
        child: Material(
          color: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ApCorner.control),
            side: BorderSide(color: p.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: ApLayout.touch),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: ApType.row),
                        if (hint != null)
                          Text(
                            hint!,
                            style: ApType.sub.copyWith(color: p.text2),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(icon, size: 18, color: p.text2),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 卡片裡的小標題。
class PartTitle extends StatelessWidget {
  const PartTitle(this.text, {super.key, this.live = false});

  final String text;
  final bool live;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    liveRegion: live,
    child: Text(text, style: ApType.section),
  );
}

/// 幾行次要的說明，一項一行。
class PartLines extends StatelessWidget {
  const PartLines(this.lines, {super.key});

  final List<String> lines;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 4,
    children: [
      for (final line in lines)
        Text(line, style: ApType.body.copyWith(color: context.ap.text2)),
    ],
  );
}
