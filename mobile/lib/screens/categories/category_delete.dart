import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../format.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ledger_pages.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../add/plain_error.dart' show AddRefusal;
import '../recurring_screen.dart';
import '../settings/edit_sheet.dart' show openSheet;
import '../settings/settings_act.dart';
import '../settings/settings_parts.dart';
import '../plan/plan_save.dart' show planUncertain;
import 'category_model.dart';
import 'category_save.dart';

/// 刪除分類：先數有幾筆交易用到，有的話要先選改到哪個分類，改完才刪。
Future<void> showCategoryDelete(
  BuildContext context, {
  required Category category,
  required List<Category> all,
}) => openSheet<void>(
  context,
  (_) => _DeleteSheet(page: context, category: category, all: all),
  keep: false,
);

class _DeleteSheet extends StatefulWidget {
  const _DeleteSheet({
    required this.page,
    required this.category,
    required this.all,
  });

  /// 打開面板的那一頁。面板先被拉掉時，結果改在頁面上說。
  final BuildContext page;
  final Category category;
  final List<Category> all;

  @override
  State<_DeleteSheet> createState() => _DeleteSheetState();
}

class _DeleteSheetState extends State<_DeleteSheet> {
  // 刪除後清單會重讀，面板裡的內容不能跟著變。
  late final List<Category> _children = [
    for (final c in widget.all)
      if (c.parentId == widget.category.id) c,
  ];
  late final _targets = moveTargets(widget.all, widget.category);
  late final _remover = CategoryRemover(widget.category, _children);
  final _act = Act();
  CategoryUses? _uses;
  Object? _failed;
  String? _target;
  bool _needTarget = false;

  /// 已經開始搬了。剩幾筆會變成 0，但還是在做同一件事。
  bool _started = false;
  String _progress = '';

  bool get _inUse => _started || (_uses?.total ?? 0) > 0;

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  @override
  void dispose() {
    _act.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    if (mounted) setState(() => _failed = null);
    final month = LedgerDate.ymd(LedgerClock.today()).substring(0, 7);
    try {
      final uses = await _remover.uses(month);
      if (mounted) setState(() => _uses = uses);
    } catch (error) {
      if (mounted) setState(() => _failed = error);
    }
  }

  Future<void> _delete() async {
    if (_act.busy) return;
    if (_inUse && _target == null) return setState(() => _needTarget = true);
    final page = widget.page;
    final name = widget.category.name;
    apHaptic(ApHaptic.deleted);
    if (_inUse) _started = true;
    final done = await _act.run(() async {
      try {
        await _remover.run(
          _inUse ? _target : null,
          onProgress: (done, left) {
            if (!mounted) return;
            setState(
              () => _progress = trKey('uiCategoriesDelMoving', {
                'done': intFmt(done),
                'left': intFmt(left),
              }),
            );
          },
        );
      } on CategoryLeftOver catch (left) {
        throw AddRefusal(
          trKey('uiCategoriesDelPartly', {'count': intFmt(left.count)}),
        );
      } on ApiException catch (error) {
        if (error.statusCode == 409) {
          throw AddRefusal(trKey('uiCategoriesDelConflict'));
        }
        // 剛才又有人用這個分類記了一筆：重新數，改成先搬走。
        if (error.statusCode == 400) unawaited(_look());
        rethrow;
      }
    }, unsure: trKey('uiCategoriesDelUnsure'));
    if (mounted) setState(() => _progress = '');
    if (done) {
      if (mounted) Navigator.pop(context);
      if (page.mounted) {
        apToast(page, trKey('uiCategoriesDelDone', {'name': name}));
      }
    } else if (!mounted && page.mounted && _act.problem != null) {
      apToast(page, _act.problem!.text, kind: ApToastKind.error);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _act,
    builder: (context, _) => PopScope(
      canPop: !_act.busy,
      // 搬到一半時留著，做完或沒做完才看得到。
      child: KeepOpen(
        when: () => _act.busy,
        child: ApSheet(
          title: trKey('uiCategoriesDelTitle', {'name': widget.category.name}),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: AbsorbPointer(
              absorbing: _act.busy,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: _content(context),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _content(BuildContext context) {
    final body = ApType.body.copyWith(color: context.ap.text2);
    final uses = _uses;
    if (uses == null) {
      return _failed == null
          ? [
              Semantics(
                liveRegion: true,
                child: Text(trKey('uiCategoriesDelChecking'), style: body),
              ),
              const SettingBones(count: 2),
            ]
          : [
              UnreadNotice(
                planUncertain(_failed!)
                    ? trKey('uiCategoriesDelFailed')
                    : actProblem(_failed!).text,
                onRetry: _look,
              ),
            ];
    }
    final stuck = _inUse && _targets.isEmpty;
    final name = widget.category.name;
    return [
      Text(
        _inUse
            ? trKey(
                _children.isEmpty
                    ? 'uiCategoriesDelUsed'
                    : 'uiCategoriesDelUsedChildren',
                {'name': name, 'count': intFmt(uses.total)},
              )
            : trKey('uiPlanNoUndo'),
        style: body,
      ),
      if (stuck)
        SettingNotice(trKey('uiCategoriesDelNoTarget'))
      else if (_inUse)
        ApSelect<String>(
          label: trKey('uiCategoriesDelTarget'),
          value: _target,
          error: _needTarget && _target == null
              ? trKey('uiCategoriesDelNeedTarget')
              : null,
          options: [
            for (final option in _targets)
              ApOption(
                option.id,
                option.name,
                detail: _parentOf(option),
                leading: ApCategoryBadge(
                  name: option.name,
                  parent: _parentOf(option) ?? '',
                  color: option.color,
                  kind: option.type,
                  small: true,
                ),
              ),
          ],
          onChanged: (id) => setState(() => _target = id),
        ),
      if (uses.rules.isNotEmpty)
        SettingNotice(
          trKey('uiCategoriesDelRules', {'names': uses.rules.join('、')}),
          action: ApButton.outline(
            label: trKey('uiCategoriesDelRulesLink'),
            onPressed: () {
              final navigator = Navigator.of(widget.page);
              Navigator.pop(context);
              navigator.push(
                MaterialPageRoute<void>(
                  builder: (_) => const RecurringScreen(),
                ),
              );
            },
          ),
        ),
      if (_effects(uses).isNotEmpty) EffectList(_effects(uses)),
      if (_progress.isNotEmpty)
        Semantics(liveRegion: true, child: Text(_progress, style: body)),
      if (_act.problem != null) ProblemNotice(_act.problem!),
      if (!stuck)
        ApButton.dangerSolid(
          label: trKey(
            _act.problem != null
                ? 'uiAppRetry'
                : _inUse
                ? 'uiCategoriesDelMoveAndDelete'
                : 'uiPlanDelete',
          ),
          large: true,
          busy: _act.busy,
          onPressed: _delete,
        ),
    ];
  }

  String? _parentOf(Category option) => option.isParent
      ? null
      : widget.all.where((c) => c.id == option.parentId).firstOrNull?.name;

  List<String> _effects(CategoryUses uses) => [
    if (_children.isNotEmpty)
      trKey('uiCategoriesDelChildren', {
        'count': _children.length,
        'names': _children.map((c) => c.name).join('、'),
      }),
    if (!_inUse) trKey('uiCategoriesDelNoTransactions'),
    if (uses.plans.isNotEmpty)
      trKey('uiCategoriesDelPlans', {'names': uses.plans.join('、')}),
    if (widget.category.type == 'expense') trKey('uiCategoriesDelInvoice'),
  ];
}
