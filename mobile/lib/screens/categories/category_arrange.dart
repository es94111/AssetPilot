import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../plan/plan_save.dart';
import '../plan/plan_widgets.dart';
import 'category_model.dart';

/// 調整順序，一次排一層。用按鈕移動，不必拖曳，單手、鍵盤和報讀軟體都能用。
/// 排好再一起存。存好時回傳 true。
class CategoryArrangeScreen extends StatefulWidget {
  const CategoryArrangeScreen({
    super.key,
    required this.kind,
    required this.groups,
  });

  final String kind;
  final List<CategoryGroup> groups;

  @override
  State<CategoryArrangeScreen> createState() => _CategoryArrangeScreenState();
}

class _CategoryArrangeScreenState extends State<CategoryArrangeScreen> {
  final _ledger = PlanLedger();
  late final _top = 'parents:${widget.kind}';
  late String _scope = _top;

  /// 動過的那幾層。
  final _drafts = <String, List<Category>>{};
  bool _saving = false;
  String? _error;

  List<Category> get _list =>
      _drafts[_scope] ??
      (_scope == _top
          ? [for (final group in widget.groups) group.parent]
          : widget.groups
                .firstWhere((g) => 'children:${g.parent.id}' == _scope)
                .children);

  void _move(int from, int to) => setState(() {
    _drafts[_scope] = moved(_list, from, to);
    _error = null;
  });

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    String? error;
    try {
      for (final MapEntry(key: scope, value: items) in _drafts.entries) {
        await _ledger.run(
          () => _ledger.api.reorderCategories(scope, [
            for (final item in items) item.id,
          ]),
        );
      }
    } catch (e) {
      // 順序重送一次結果一樣，不確定時再試一次就好。
      error = planUncertain(e) ? trKey('uiSettingsUnsure') : planSaveError(e);
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error;
    });
    if (error != null) return;
    apHaptic(ApHaptic.saved);
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final items = _list;
    final layers = [
      ApOption(_top, trKey('uiCategoriesArrangeTop')),
      for (final (:parent, :children) in widget.groups)
        if (children.length > 1)
          ApOption(
            'children:${parent.id}',
            trKey('uiCategoriesFormUnder', {'name': parent.name}),
          ),
    ];
    return PlanForm(
      ledgerId: _ledger.id,
      title: trKey('uiCategoriesSort'),
      saveLabel: trKey(_error == null ? 'uiPlanSave' : 'uiAppRetry'),
      busy: _saving,
      error: _error,
      dirty: () => _drafts.isNotEmpty,
      onSave: _drafts.isEmpty ? null : _save,
      children: [
        Text(
          trKey('uiCategoriesArrangeHint'),
          style: ApType.body.copyWith(color: p.text2),
        ),
        if (layers.length > 1)
          ApSelect<String>(
            label: trKey('uiCategoriesArrangeWhich'),
            value: _scope,
            options: layers,
            onChanged: (scope) => setState(() => _scope = scope),
          ),
        if (items.length < 2)
          Text(
            trKey('uiCategoriesArrangeNone'),
            style: ApType.body.copyWith(color: p.text2),
          )
        else
          ApCard.rows(
            dividerInset: 16,
            rows: [
              for (final (index, item) in items.indexed)
                _ArrangeRow(
                  key: ValueKey('arrange-${item.id}'),
                  item: item,
                  first: index == 0,
                  last: index == items.length - 1,
                  onMove: (to) => _move(index, switch (to) {
                    _To.top => 0,
                    _To.up => index - 1,
                    _To.down => index + 1,
                  }),
                ),
            ],
          ),
      ],
    );
  }
}

enum _To { top, up, down }

class _ArrangeRow extends StatelessWidget {
  const _ArrangeRow({
    super.key,
    required this.item,
    required this.first,
    required this.last,
    required this.onMove,
  });

  final Category item;
  final bool first, last;
  final ValueChanged<_To> onMove;

  @override
  Widget build(BuildContext context) {
    final name = {'name': item.name};
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ApIconButton(
          icon: ApIcons.arrowUpToLine,
          label: trKey('uiCategoriesArrangeToTop', name),
          onPressed: first ? null : () => onMove(_To.top),
        ),
        ApIconButton(
          icon: ApIcons.arrowUp,
          label: trKey('uiCategoriesArrangeUp', name),
          onPressed: first ? null : () => onMove(_To.up),
        ),
        ApIconButton(
          icon: ApIcons.arrowDown,
          label: trKey('uiCategoriesArrangeDown', name),
          onPressed: last ? null : () => onMove(_To.down),
        ),
      ],
    );
    final big = MediaQuery.textScalerOf(context).scale(16) >= 22;
    final title = Text(item.name, style: ApType.row);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, big ? 8 : 4, 4, 4),
      child: big
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, buttons],
            )
          : Row(
              children: [
                Expanded(child: title),
                buttons,
              ],
            ),
    );
  }
}
