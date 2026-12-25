import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'tx_refs.dart';

/// 選分類的面板：每個大類一段，下面是圖示格。取消時回傳 null。
///
/// [kinds] 是可以選的收支種類；兩種都有時上面多一排切換，[kindNote] 說明會改到
/// 哪幾筆。[parents] 為 true 時整個大類也能選。[extras] 是放在最前面、
/// 不是分類的選項，例如「全部」。
Future<({String id, String kind})?> txPickCategory(
  BuildContext context, {
  required TxRefs refs,
  required List<String> kinds,
  String value = '',
  bool parents = false,
  List<(String, String)> extras = const [],
  String? title,
  String Function(String kind)? kindNote,
}) => apShowSheet<({String id, String kind})>(
  context,
  title: title ?? trKey('uiAppTxPickCategory'),
  builder: (context) => _CategoryPicker(
    refs: refs,
    kinds: kinds,
    value: value,
    parents: parents,
    extras: extras,
    kindNote: kindNote,
  ),
);

class _CategoryPicker extends StatefulWidget {
  const _CategoryPicker({
    required this.refs,
    required this.kinds,
    required this.value,
    required this.parents,
    required this.extras,
    required this.kindNote,
  });

  final TxRefs refs;
  final List<String> kinds;
  final String value;
  final bool parents;
  final List<(String, String)> extras;
  final String Function(String kind)? kindNote;

  @override
  State<_CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<_CategoryPicker> {
  late String _kind = () {
    final current = widget.refs.category(widget.value)?.type;
    return widget.kinds.contains(current) ? current! : widget.kinds.first;
  }();

  void _pick(String id) => Navigator.pop(context, (id: id, kind: _kind));

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final refs = widget.refs;
    final note = widget.kindNote?.call(_kind) ?? '';
    final groups = [
      for (final parent in refs.parents(_kind)) (parent, refs.children(parent)),
    ].where((group) => widget.parents || group.$2.isNotEmpty).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.kinds.length > 1)
            ApSegmented<String>(
              options: [
                for (final kind in widget.kinds) (kind, _kindName(kind)),
              ],
              value: _kind,
              onChanged: (kind) => setState(() => _kind = kind),
            ),
          if (note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(note, style: ApType.body.copyWith(color: p.text2)),
            ),
          if (widget.extras.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final (id, label) in widget.extras)
                    ApChip(
                      label: label,
                      selected: widget.value == id,
                      onTap: () => _pick(id),
                    ),
                ],
              ),
            ),
          if (groups.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                trKey('uiAppTxNoCategories'),
                style: ApType.body.copyWith(color: p.text2),
                textAlign: TextAlign.center,
              ),
            ),
          for (final (parent, children) in groups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
              child: Semantics(
                header: true,
                child: Text(
                  parent.name,
                  style: ApType.sub.copyWith(
                    color: p.text2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            _Grid([
              if (widget.parents)
                _Cell(
                  item: parent,
                  parent: '',
                  label: children.isEmpty
                      ? parent.name
                      : trKey('uiAppTxWholeGroup', {'name': parent.name}),
                  selected: parent.id == widget.value,
                  onTap: () => _pick(parent.id),
                ),
              for (final child in children)
                _Cell(
                  item: child,
                  parent: parent.name,
                  label: child.name,
                  selected: child.id == widget.value,
                  onTap: () => _pick(child.id),
                ),
            ]),
          ],
        ],
      ),
    );
  }
}

String _kindName(String kind) => kind == 'income'
    ? trKey('featuresTransactionsTypeLabelsIncome')
    : trKey('featuresTransactionsTypeLabelsExpense');

class _Grid extends StatelessWidget {
  const _Grid(this.cells);

  final List<Widget> cells;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wanted = MediaQuery.textScalerOf(context).scale(13) * 6.2;
      final columns = (box.maxWidth / wanted).floor().clamp(2, 7);
      final narrow = columns > 4 && box.maxWidth < 480 ? 4 : columns;
      return Column(
        children: [
          for (var i = 0; i < cells.length; i += narrow)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = i; j < i + narrow; j++)
                    Expanded(
                      child: j < cells.length ? cells[j] : const SizedBox(),
                    ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.item,
    required this.parent,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Category item;
  final String parent;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final radius = BorderRadius.circular(ApCorner.control);
    return MergeSemantics(
      child: Semantics(
        button: true,
        inMutuallyExclusiveGroup: true,
        selected: selected,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Material(
            color: selected ? p.accentSoft : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: selected
                  ? BorderSide(color: p.accentText)
                  : BorderSide.none,
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                child: Column(
                  children: [
                    ApCategoryBadge(
                      name: item.name,
                      parent: parent,
                      color: item.color,
                      kind: item.type,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: ApType.sub.copyWith(
                        color: selected ? p.accentText : p.text,
                        fontWeight: selected ? FontWeight.w600 : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
