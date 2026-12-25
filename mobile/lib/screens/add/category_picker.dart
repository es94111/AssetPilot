import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';

/// 全部分類：左邊父分類、右邊子分類，上面可以搜尋。選好回傳子分類的識別碼。
///
/// 搜尋同時找子分類、父分類，和以前寫過的店名（[shops] 是店名對分類）。
Future<String?> pickFromAllCategories(
  BuildContext context, {
  required List<Category> categories,
  required String type,
  required String? selected,
  required Map<String, String> shops,
}) => apShowSheet<String>(
  context,
  title: trKey('uiAddAllCategories'),
  scrollable: false,
  builder: (context) => _Picker(
    categories: categories.where((c) => c.type == type).toList(),
    selected: selected,
    shops: shops,
  ),
);

class _Picker extends StatefulWidget {
  const _Picker({
    required this.categories,
    required this.selected,
    required this.shops,
  });

  final List<Category> categories;
  final String? selected;
  final Map<String, String> shops;

  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  String _query = '';
  late final List<Category> _parents = [
    for (final c in widget.categories)
      if (c.isParent) c,
  ];
  late String? _parentId =
      _byId(widget.selected)?.parentId ?? _parents.firstOrNull?.id;

  Category? _byId(String? id) =>
      widget.categories.where((c) => c.id == id).firstOrNull;

  List<Category> _childrenOf(String? parentId) => [
    for (final c in widget.categories)
      if (!c.isParent && c.parentId == parentId) c,
  ];

  /// 名稱符合的在前，店名符合的在後，同一個分類只出現一次。
  List<(Category, String)> _found() {
    final query = _query.toLowerCase();
    final out = <String, (Category, String)>{};
    for (final c in widget.categories.where((c) => !c.isParent)) {
      final parent = _byId(c.parentId)?.name ?? '';
      if ('${c.name}\n$parent'.toLowerCase().contains(query)) {
        out[c.id] = (c, parent);
      }
    }
    for (final MapEntry(key: shop, value: id) in widget.shops.entries) {
      final category = _byId(id);
      if (category == null || category.isParent || out.containsKey(id)) {
        continue;
      }
      if (shop.toLowerCase().contains(query)) {
        out[id] = (category, trKey('uiAddUsedAt', {'shop': shop}));
      }
    }
    return out.values.toList();
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return SizedBox(
      height: height * .72,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: ApSearchField(
              label: trKey('uiAddSearchCategory'),
              onChanged: (text) => setState(() => _query = text.trim()),
            ),
          ),
          Expanded(child: _query.isEmpty ? _columns(context) : _results()),
        ],
      ),
    );
  }

  Widget _columns(BuildContext context) {
    final p = context.ap;
    final children = _childrenOf(_parentId);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 2,
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: [
              for (final parent in _parents)
                Semantics(
                  button: true,
                  selected: parent.id == _parentId,
                  child: Material(
                    color: parent.id == _parentId
                        ? p.accentSoft
                        : p.accentSoft.withValues(alpha: 0),
                    borderRadius: BorderRadius.circular(ApCorner.control),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(ApCorner.control),
                      onTap: () => setState(() => _parentId = parent.id),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 52),
                        alignment: AlignmentDirectional.centerStart,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Text(
                          parent.name,
                          style: ApType.row.copyWith(
                            color: parent.id == _parentId
                                ? p.accentText
                                : p.text2,
                            fontWeight: parent.id == _parentId
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        VerticalDivider(width: 1, color: p.line),
        Expanded(
          flex: 3,
          child: children.isEmpty
              ? _empty(trKey('uiAddNoChildren'))
              : ListView(
                  key: ValueKey(_parentId),
                  padding: EdgeInsets.zero,
                  children: [for (final child in children) _row(child, null)],
                ),
        ),
      ],
    );
  }

  Widget _results() {
    final found = _found();
    if (found.isEmpty) return _empty(trKey('uiAddCategoryNotFound'));
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        for (final (category, detail) in found) _row(category, detail),
      ],
    );
  }

  Widget _empty(String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: ApType.body.copyWith(color: context.ap.text2),
      ),
    ),
  );

  Widget _row(Category category, String? detail) {
    final p = context.ap;
    final selected = category.id == widget.selected;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          key: ValueKey('pick-category-${category.id}'),
          onTap: () => Navigator.pop(context, category.id),
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                ApCategoryBadge(
                  name: category.name,
                  parent: _byId(category.parentId)?.name ?? '',
                  color: category.color,
                  kind: category.type,
                  small: true,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        category.name,
                        style: ApType.row.copyWith(
                          color: selected ? p.accentText : p.text,
                        ),
                      ),
                      if (detail != null && detail.isNotEmpty)
                        Text(
                          detail,
                          style: ApType.sub.copyWith(color: p.text2),
                        ),
                    ],
                  ),
                ),
                if (selected)
                  Icon(ApIcons.check, size: 20, color: p.accentText),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
