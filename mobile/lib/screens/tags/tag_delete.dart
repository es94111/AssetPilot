import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../format.dart';
import '../../l10n.dart';
import '../../ledger_pages.dart';
import '../../ui/ui.dart';
import '../plan/plan_save.dart' show PlanLedger, planUncertain;
import '../settings/edit_sheet.dart' show openSheet;
import '../settings/settings_act.dart';
import '../settings/settings_parts.dart';
import 'tag_model.dart';
import 'tag_save.dart';

/// 刪除標籤。先向伺服器問現在有幾筆交易貼了它，說清楚會怎樣才刪。
Future<void> showTagDelete(BuildContext context, Tag tag) => openSheet<void>(
  context,
  (_) => _DeleteSheet(page: context, tag: tag),
  keep: false,
);

class _DeleteSheet extends StatefulWidget {
  const _DeleteSheet({required this.page, required this.tag});

  /// 打開面板的那一頁。面板先被拉掉時，結果改在頁面上說。
  final BuildContext page;
  final Tag tag;

  @override
  State<_DeleteSheet> createState() => _DeleteSheetState();
}

class _DeleteSheetState extends State<_DeleteSheet> {
  final _ledger = PlanLedger();
  final _act = Act();

  /// 現在的樣子。還沒讀到時是 null。
  Tag? _now;
  Object? _failed;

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
    setState(() => _failed = null);
    try {
      final all = await _ledger.run(listTags);
      if (!mounted) return;
      final now = all.where((tag) => tag.id == widget.tag.id).firstOrNull;
      if (now == null) return _done(widget.tag.name); // 別處已經刪掉了
      setState(() => _now = now);
    } catch (error) {
      if (mounted) setState(() => _failed = error);
    }
  }

  void _done(String name) {
    final page = widget.page;
    if (mounted) apClose(context);
    if (page.mounted) {
      apToast(page, trKey('uiCategoriesDelDone', {'name': name}));
    }
  }

  Future<void> _delete(Tag tag) async {
    if (_act.busy) return;
    final page = widget.page;
    apHaptic(ApHaptic.deleted);
    final done = await _act.run(
      () => _ledger.run(() => removeTag(tag.id)),
      unsure: trKey('uiAppTagsDelUnsure'),
    );
    if (done) {
      _done(tag.name);
    } else if (!mounted && page.mounted && _act.problem != null) {
      apToast(page, _act.problem!.text, kind: ApToastKind.error);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _act,
    builder: (context, _) => PopScope(
      canPop: !_act.busy,
      child: KeepOpen(
        when: () => _act.busy,
        child: ApSheet(
          title: trKey('uiTagsDelTitle'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: AbsorbPointer(
              absorbing: _act.busy,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: _content(),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _content() {
    final tag = _now ?? widget.tag;
    return [
      Row(
        children: [
          ApCategoryBadge(name: '', color: tag.color),
          const SizedBox(width: 12),
          Expanded(child: Text(tag.name, style: ApType.section)),
        ],
      ),
      if (_failed case final error?)
        UnreadNotice(
          planUncertain(error)
              ? trKey('uiAppTagsDelUnread')
              : actProblem(error).text,
          onRetry: _look,
        )
      else if (_now == null)
        const SettingBones()
      else ...[
        EffectList([
          if (tag.used == 0)
            trKey('uiTagsDelUnused')
          else ...[
            trKey('uiTagsDelUsed', {'count': intFmt(tag.used)}),
            if (tag.isActive) trKey('uiTagsDelOff'),
          ],
          trKey('uiPlanNoUndo'),
        ]),
        if (_act.problem != null) ProblemNotice(_act.problem!),
        ApButton.dangerSolid(
          label: trKey(_act.problem == null ? 'uiPlanDelete' : 'uiAppRetry'),
          large: true,
          busy: _act.busy,
          onPressed: () => _delete(tag),
        ),
      ],
    ];
  }
}
