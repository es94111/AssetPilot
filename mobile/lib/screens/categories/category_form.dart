import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../format.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../offline/offline_draft_core.dart' show isSameLedger;
import '../../ui/ui.dart';
import '../plan/plan_save.dart';
import '../plan/plan_widgets.dart';
import '../transactions/tx_filter.dart';
import '../transactions_screen.dart';
import 'category_colors.dart';
import 'category_model.dart';
import 'category_save.dart';

/// 表單關掉時要接著做的事。
sealed class CategoryResult {
  const CategoryResult();
}

class CategorySaved extends CategoryResult {
  const CategorySaved(this.message);

  final String message;
}

/// 在這個分類底下再新增一個。
class CategoryAddChild extends CategoryResult {
  const CategoryAddChild(this.parent);

  final Category parent;
}

class CategoryDelete extends CategoryResult {
  const CategoryDelete(this.category);

  final Category category;
}

/// 新增或修改分類。
class CategoryFormScreen extends StatefulWidget {
  const CategoryFormScreen({
    super.key,
    this.existing,
    required this.type,
    this.parentId = '',
    required this.all,
  });

  final Category? existing;

  /// 新增時先選好的種類與父分類。
  final String type;
  final String parentId;

  /// 打開時的清單。剛才其實有存好、只是沒收到回應時，再試一次不能被同名擋下，
  /// 所以只和打開時的比。
  final List<Category> all;

  @override
  State<CategoryFormScreen> createState() => _CategoryFormScreenState();
}

class _CategoryFormScreenState extends State<CategoryFormScreen> {
  final _saver = CategorySaver();
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late String _type = widget.existing?.type ?? widget.type;
  // 沒存過顏色的當成自動，不要默默存成灰色。
  late String _color = switch (widget.existing?.color) {
    null || missingColor => autoColor,
    final color => color,
  };
  late String _parentId = widget.existing?.parentId ?? widget.parentId;
  late final String _opened = _state();
  String? _nameError, _error;
  bool _saving = false;

  /// 全部用了幾筆，包含子分類。還沒讀到時是 null。
  num? _total;

  Category? get _item => widget.existing;

  @override
  void initState() {
    super.initState();
    _opened;
    final item = _item;
    if (item == null) return;
    _total = usedEver(widget.all, item);
    if (_total == null) unawaited(_count(item));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String _state() => '${_name.text}\n$_type\n$_color\n$_parentId';

  Future<void> _count(Category item) async {
    try {
      final total = await _saver.total(item.id);
      if (mounted) setState(() => _total = total);
    } catch (_) {
      // 讀不到就不寫筆數，也不讓人改支出或收入。
    }
  }

  bool get _hasChildren =>
      _item != null && widget.all.any((c) => c.parentId == _item!.id);

  /// 交易的支出、收入不會跟著分類改，用過的分類換種類會對不起來。
  bool get _kindFree =>
      _item == null ? widget.parentId.isEmpty : _total == 0 && !_hasChildren;

  List<Category> get _parents => [
    for (final (:parent, children: _) in groupCategories(widget.all, _type))
      if (parent.isParent && parent.id != _item?.id) parent,
  ];

  Category? get _parent => _parents.where((c) => c.id == _parentId).firstOrNull;

  Future<void> _save() async {
    if (_saving) return;
    final body = {
      'name': _name.text.trim(),
      'type': _type,
      'color': _color,
      'parentId': _parent?.id ?? '',
    };
    final name = body['name']!;
    final problem = name.isEmpty
        ? trKey('uiCategoriesFormNeedName')
        : nameTaken(
            widget.all,
            id: _item?.id ?? '',
            name: name,
            type: _type,
            parentId: body['parentId']!,
          )
        ? trKey('uiCategoriesFormNameUsed', {'name': name})
        : null;
    if (problem != null) return setState(() => _nameError = problem);
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    String? error;
    try {
      final item = _item;
      final saved = item == null
          ? await _saver.create(body)
          : await _saver.update(item.id, body);
      if (saved == PlanSaved.gone) error = trKey('uiCategoriesFormGone');
    } catch (e) {
      error = planSaveError(e);
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error;
    });
    if (error != null) return;
    apHaptic(ApHaptic.saved);
    Navigator.of(context).pop(
      CategorySaved(
        trKey(
          _item == null ? 'uiCategoriesFormCreated' : 'uiCategoriesFormUpdated',
          {'name': name},
        ),
      ),
    );
  }

  Future<void> _leaveFor(CategoryResult next) async {
    if (_state() != _opened && !await PlanForm.leave(context)) return;
    if (mounted) Navigator.of(context).pop(next);
  }

  void _seeTransactions(Category item) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          TransactionsScreen(initialFilter: TxFilter(categoryId: item.id)),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      ApiClient.instance.activeLedgerReadOnlyChanges,
      ApiClient.instance.activeLedgerChanges,
    ]),
    builder: (context, _) {
      final readOnly = ApiClient.instance.activeLedgerReadOnly;
      final item = _item;
      // App 換到別本帳以後只能存這一個分類，不能再從這裡去看或改別的。
      final elsewhere = !isSameLedger(
        _saver.ledger.id,
        ApiClient.instance.activeLedgerId,
      );
      return PlanForm(
        ledgerId: _saver.ledger.id,
        title: trKey(item == null ? 'uiCategoriesAdd' : 'uiCategoriesEdit'),
        saveLabel: trKey(
          _error != null
              ? 'uiAppRetry'
              : item == null
              ? 'uiPlanSave'
              : 'uiPlanSaveChanges',
        ),
        busy: _saving,
        dirty: () => _state() != _opened,
        error: readOnly ? trKey('ledgerReadOnlyNotice') : _error,
        onSave: readOnly ? null : _save,
        onDelete: item == null || readOnly || elsewhere
            ? null
            : () => _leaveFor(CategoryDelete(item)),
        children: [
          if (item != null && _total != null)
            _usage(context, item, link: !elsewhere),
          if (_kindFree) _kinds(),
          _nameField(),
          ApSelect<String>(
            label: trKey('uiCategoriesFormParent'),
            value: _parent?.id ?? '',
            helper: trKey(
              _hasChildren
                  ? 'uiCategoriesFormHasChildren'
                  : 'uiCategoriesFormParentHint',
            ),
            options: [
              ApOption('', trKey('uiCategoriesFormTop')),
              for (final option in _parents)
                ApOption(
                  option.id,
                  trKey('uiCategoriesFormUnder', {'name': option.name}),
                  leading: ApCategoryBadge(
                    name: option.name,
                    color: option.color,
                    kind: option.type,
                    small: true,
                  ),
                ),
            ],
            onChanged: _hasChildren
                ? null
                : (value) => setState(() {
                    _parentId = value;
                    _nameError = null;
                  }),
          ),
          CategoryColors(
            value: _color,
            onChanged: (color) => setState(() => _color = color),
          ),
          if (item != null && item.isParent && !readOnly && !elsewhere)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ApButton.outline(
                label: trKey('uiCategoriesFormAddChild'),
                icon: ApIcons.plus,
                onPressed: () => _leaveFor(CategoryAddChild(item)),
              ),
            ),
        ],
      );
    },
  );

  Widget _kinds() => ApSegmented<String>(
    options: [
      ('expense', trKey('featuresCommonExpense')),
      ('income', trKey('featuresCommonIncome')),
    ],
    value: _type,
    onChanged: (type) => setState(() {
      _type = type;
      _parentId = '';
      _nameError = null;
    }),
  );

  Widget _nameField() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        // 和輸入框對齊，標題的高度跟著系統字級變。
        padding: EdgeInsets.only(
          top: MediaQuery.textScalerOf(context).scale(20) + 10,
        ),
        child: ApCategoryBadge(
          name: _name.text,
          parent: _parent?.name ?? '',
          color: _color,
          kind: _type,
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: ApField(
          label: trKey('uiCategoriesFormName'),
          controller: _name,
          autofocus: _item == null,
          helper: trKey('uiCategoriesFormIconHint'),
          error: _nameError,
          inputFormatters: [LengthLimitingTextInputFormatter(50)],
          onChanged: (_) => setState(() => _nameError = null),
        ),
      ),
    ],
  );

  Widget _usage(BuildContext context, Category item, {required bool link}) {
    final total = _total!;
    final year = usedThisYear(widget.all, item);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Text(
          total == 0
              ? trKey('uiCategoriesFormUnused')
              : year == null
              ? trKey('uiCategoriesFormUsedAll', {'total': intFmt(total)})
              : trKey('uiCategoriesFormUsed', {
                  'year': intFmt(year),
                  'total': intFmt(total),
                }),
          style: ApType.body.copyWith(color: context.ap.text2),
        ),
        if (total > 0 && link)
          ApLink(
            label: trKey('uiCategoriesFormSee'),
            onTap: () => _seeTransactions(item),
          ),
      ],
    );
  }
}
