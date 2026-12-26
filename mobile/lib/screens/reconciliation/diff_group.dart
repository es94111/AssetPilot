import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'diff_row.dart';
import 'gap.dart';

/// 一種差異：標題、一句說明、每一筆。
class DiffGroup extends StatefulWidget {
  const DiffGroup({
    super.key,
    required this.kind,
    required this.items,
    this.plain = false,
    required this.ledgerId,
    required this.today,
    required this.lines,
    required this.marks,
    required this.booked,
    required this.canWrite,
    required this.likely,
    required this.opening,
    required this.onMark,
    required this.onAdd,
    required this.onOpen,
  });

  final DiffKind kind;
  final List<DiffItem> items;

  /// 只列清單，前面放「期間以外」的說明，不要標題和外框。
  final bool plain;
  final String ledgerId, today;
  final List<int> lines;
  final Marks marks;
  final Map<String, Booked> booked;
  final bool canWrite;

  /// 金額剛好等於差額的那一筆。
  final String? likely;

  /// 正在打開的那一筆。
  final String opening;
  final void Function(DiffItem item, DiffMark? mark) onMark;
  final ValueChanged<DiffItem> onAdd, onOpen;

  @override
  State<DiffGroup> createState() => _DiffGroupState();
}

class _DiffGroupState extends State<DiffGroup>
    with AutomaticKeepAliveClientMixin {
  /// 一次列出幾筆。全部帳戶一起比時，帳上多出來的可能有上千筆。
  static const _step = 50;
  int _limit = _step;

  @override
  bool get wantKeepAlive => _limit > _step;

  void _more() {
    setState(() => _limit += _step);
    updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = context.ap;
    final items = widget.items;
    final rows = [
      for (final item in items.take(_limit))
        DiffRow(
          key: ValueKey(item.id),
          item: item,
          ledgerId: widget.ledgerId,
          today: widget.today,
          lines: widget.lines,
          mark: widget.marks[item.id],
          booked: widget.booked[item.id],
          canWrite: widget.canWrite,
          likely: widget.likely == item.id,
          opening: widget.opening == item.id,
          onMark: (mark) => widget.onMark(item, mark),
          onAdd: () => widget.onAdd(item),
          onOpen: () => widget.onOpen(item),
        ),
      if (items.length > _limit)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            spacing: 8,
            children: [
              Text(
                trKey('uiReconcileItemShown', {
                  'count': _limit,
                  'total': items.length,
                }),
                style: ApType.sub.copyWith(color: p.text2),
              ),
              ApButton.outline(
                label: trKey('uiReconcileItemMore'),
                onPressed: _more,
              ),
            ],
          ),
        ),
    ];
    if (widget.plain) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              trKey('uiReconcileResultOutsideHint'),
              style: ApType.body.copyWith(color: p.text2),
            ),
          ),
          for (final row in rows) ...[Divider(height: 1, color: p.line), row],
        ],
      );
    }
    final (title, hint) = switch (widget.kind) {
      DiffKind.mismatch => (
        'uiReconcileGroupAmount_mismatch',
        'uiReconcileGroupAmount_mismatch_hint',
      ),
      DiffKind.statementOnly => (
        'uiReconcileGroupStatement_only',
        'uiReconcileGroupStatement_only_hint',
      ),
      DiffKind.ledgerOnly => (
        'uiReconcileGroupLedger_only',
        'uiReconcileGroupLedger_only_hint',
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Semantics(
                header: true,
                child: Text(
                  trKey(title, {'count': items.length}),
                  style: ApType.section,
                ),
              ),
              Text(
                trKey(items.isEmpty ? 'uiReconcileGroupNone_hint' : hint),
                style: ApType.body.copyWith(color: p.text2),
              ),
            ],
          ),
        ),
        if (rows.isNotEmpty) ApCard.rows(dividerInset: 16, rows: rows),
      ],
    );
  }
}
