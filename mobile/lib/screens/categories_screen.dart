import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../format.dart';
import '../l10n.dart';
import '../ledger_clock.dart';
import '../models.dart';
import '../ui/ui.dart';
import 'categories/category_arrange.dart';
import 'categories/category_delete.dart';
import 'categories/category_form.dart';
import 'categories/category_model.dart';
import 'ledger_title.dart';
import 'plan/plan_source.dart';
import 'plan/plan_widgets.dart' show PlanFailed, PlanStale;
import 'settings/settings_act.dart';
import 'settings/settings_parts.dart';
import 'transactions/tx_filter.dart';
import 'transactions_screen.dart';

/// 分類不多時一眼就看完，不用搜尋。
const _searchFrom = 15;

class _CategorySource extends PlanSource<List<Category>> {
  @override
  Future<List<Category>> fetch() async => [
    for (final row in await api.categories(usage: true))
      Category.fromJson((row as Map).cast<String, dynamic>()),
  ];
}

/// 分類：支出與收入各有哪些、今年各用了幾筆。能修改的人點一個打開表單，
/// 只能看的人點了去看今年的交易。
class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  final _source = _CategorySource();
  final _search = TextEditingController();
  final _restoring = Act();
  String _kind = 'expense';

  @override
  void initState() {
    super.initState();
    _source.start();
  }

  @override
  void dispose() {
    _source.dispose();
    _search.dispose();
    _restoring.dispose();
    super.dispose();
  }

  void _say(String text, [ApToastKind kind = ApToastKind.success]) {
    if (mounted) apToast(context, text, kind: kind);
  }

  Future<T?> _push<T>(Widget page) => Navigator.of(
    context,
    rootNavigator: true,
  ).push<T>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => page));

  Future<void> _openForm({Category? existing, String parentId = ''}) async {
    final all = _source.data;
    if (all == null || ApiClient.instance.activeLedgerReadOnly) return;
    final result = await _push<CategoryResult>(
      CategoryFormScreen(
        existing: existing,
        type: _kind,
        parentId: parentId,
        all: all,
      ),
    );
    if (!mounted) return;
    switch (result) {
      case CategorySaved(:final message):
        _say(message);
      case CategoryAddChild(:final parent):
        await _openForm(parentId: parent.id);
      case CategoryDelete(:final category):
        await showCategoryDelete(context, category: category, all: all);
      case null:
    }
  }

  Future<void> _arrange(List<CategoryGroup> groups) async {
    final done = await _push<bool>(
      CategoryArrangeScreen(kind: _kind, groups: groups),
    );
    if (done == true) _say(trKey('uiCategoriesArrangeDone'));
  }

  Future<void> _restore() async {
    var restored = 0;
    final done = await _restoring.run(() async {
      final reply = await ApiClient.instance.restoreDefaultCategories();
      restored = (reply['restored'] as num? ?? 0).toInt();
    }, onUnsure: _source.load);
    if (!done) return;
    _say(
      restored > 0
          ? trKey('uiCategoriesRestored', {'count': restored})
          : trKey('uiCategoriesRestoredNone'),
      restored > 0 ? ApToastKind.success : ApToastKind.plain,
    );
  }

  /// 今年用這個分類記的交易，和右邊的筆數相同。
  void _seeTransactions(Category category) {
    final year = LedgerClock.today().year;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TransactionsScreen(
          initialFilter: TxFilter(
            from: DateTime(year),
            to: DateTime(year, 12, 31),
            categoryId: category.id,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _source,
      _restoring,
      _search,
      ApiClient.instance.activeLedgerReadOnlyChanges,
    ]),
    builder: (context, _) {
      final canWrite = !ApiClient.instance.activeLedgerReadOnly;
      final all = _source.data;
      final groups = all == null
          ? const <CategoryGroup>[]
          : groupCategories(all, _kind);
      return ApScaffold(
        titleWidget: LedgerPageTitle(trKey('uiShellTabsCategories')),
        actions: [
          if (canWrite && groups.isNotEmpty)
            ApIconButton(
              icon: ApIcons.plus,
              label: trKey('uiCategoriesAdd'),
              onPressed: _openForm,
            ),
        ],
        body: SettingsBody(
          onRefresh: _source.load,
          first: [
            if (all != null && _source.error != null)
              PlanStale(
                error: _source.error,
                at: _source.savedAt,
                onRetry: _source.loading ? null : _source.load,
              ),
            if (all == null && _source.error != null)
              PlanFailed(error: _source.error, onRetry: _source.load)
            else ...[
              _tools(groups, canWrite),
              if (all == null)
                ApCard(child: ApSkeleton.rows(count: 8))
              else if (groups.isEmpty)
                _empty(canWrite)
              else
                ..._list(all, groups, canWrite),
            ],
          ],
        ),
      );
    },
  );

  int _size(List<CategoryGroup> groups) =>
      groups.fold(0, (sum, group) => sum + 1 + group.children.length);

  Widget _tools(List<CategoryGroup> groups, bool canWrite) {
    final size = _size(groups);
    final kinds = ApSegmented<String>(
      options: [
        ('expense', trKey('featuresCommonExpense')),
        ('income', trKey('featuresCommonIncome')),
      ],
      value: _kind,
      onChanged: (kind) {
        _search.clear();
        setState(() => _kind = kind);
      },
    );
    final sort = canWrite && size > 1
        ? ApButton.text(
            label: trKey('uiCategoriesSort'),
            icon: ApIcons.arrowDownUp,
            onPressed: () => _arrange(groups),
          )
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (bigText(context)) ...[
          kinds,
          if (sort != null)
            Align(alignment: AlignmentDirectional.centerEnd, child: sort),
        ] else
          Row(
            children: [
              Expanded(child: kinds),
              if (sort != null) ...[const SizedBox(width: 8), sort],
            ],
          ),
        if (size >= _searchFrom) ...[
          const SizedBox(height: 8),
          ApSearchField(
            label: trKey('uiCategoriesSearch'),
            controller: _search,
          ),
        ],
      ],
    );
  }

  List<Widget> _list(
    List<Category> all,
    List<CategoryGroup> groups,
    bool canWrite,
  ) {
    final p = context.ap;
    final shown = _size(groups) >= _searchFrom
        ? searchGroups(groups, _search.text)
        : groups;
    final counted = all.every((c) => c.usedThisYear != null);
    final quiet = ApType.sub.copyWith(color: p.text2);
    if (shown.isEmpty) {
      return [
        ApCard(
          child: ApEmptyState(
            title: trKey('uiCategoriesSearchNone', {
              'keyword': _search.text.trim(),
            }),
            actionLabel: trKey('uiCategoriesSearchClear'),
            onAction: _search.clear,
          ),
        ),
      ];
    }
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 12,
          children: [
            Semantics(
              header: true,
              child: Text(
                trKey(
                  _kind == 'income'
                      ? 'uiCategoriesHeadIncome'
                      : 'uiCategoriesHeadExpense',
                ),
                style: ApType.section,
              ),
            ),
            if (counted) Text(trKey('uiCategoriesCountHead'), style: quiet),
          ],
        ),
      ),
      for (final group in shown)
        _GroupCard(
          key: ValueKey('category-${group.parent.id}'),
          group: group,
          all: all,
          onTap: canWrite
              ? (category) => unawaited(_openForm(existing: category))
              : _seeTransactions,
        ),
      if (counted)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(trKey('uiCategoriesCountNote'), style: quiet),
        ),
    ];
  }

  Widget _empty(bool canWrite) => ApCard(
    child: Column(
      children: [
        ApEmptyState(
          title: trKey(
            _kind == 'income'
                ? 'uiCategoriesEmptyIncome'
                : 'uiCategoriesEmptyExpense',
          ),
          message: trKey(
            canWrite ? 'uiCategoriesEmptyHint' : 'uiCategoriesEmptyViewer',
          ),
          actionLabel: canWrite ? trKey('uiCategoriesAdd') : null,
          onAction: canWrite ? _openForm : null,
        ),
        if (canWrite)
          ApButton.outline(
            label: trKey('uiCategoriesRestore'),
            busy: _restoring.busy,
            onPressed: _restore,
          ),
        if (_restoring.problem != null) ...[
          const SizedBox(height: 12),
          ProblemNotice(_restoring.problem!),
        ],
      ],
    ),
  );
}

/// 一個父分類和底下的子分類。
class _GroupCard extends StatelessWidget {
  const _GroupCard({
    super.key,
    required this.group,
    required this.all,
    required this.onTap,
  });

  final CategoryGroup group;
  final List<Category> all;
  final ValueChanged<Category> onTap;

  @override
  Widget build(BuildContext context) => ApCard(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _row(context, group.parent),
        for (final child in group.children)
          _row(context, child, parent: group.parent),
      ],
    ),
  );

  Widget _row(BuildContext context, Category category, {Category? parent}) {
    final count = usedThisYear(all, category);
    final big = bigText(context);
    final amount = count == null
        ? null
        : Text(
            trKey('uiCategoriesCount', {'count': intFmt(count)}),
            style: ApType.body.copyWith(
              color: context.ap.text2,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          );
    final name = Text(
      category.name,
      style: parent == null
          ? ApType.row.copyWith(fontWeight: FontWeight.w600)
          : ApType.row,
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () => onTap(category),
          child: Container(
            constraints: BoxConstraints(minHeight: parent == null ? 56 : 48),
            padding: EdgeInsets.fromLTRB(
              parent == null ? 16 : (big ? 32 : 60),
              6,
              16,
              6,
            ),
            child: Row(
              children: [
                ApCategoryBadge(
                  name: category.name,
                  parent: parent?.name ?? '',
                  color: category.color,
                  kind: category.type,
                  small: parent != null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: big && amount != null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [name, amount],
                        )
                      : name,
                ),
                if (!big && amount != null) ...[
                  const SizedBox(width: 12),
                  amount,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
