import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanText;
import '../reports/report_words.dart' show shortDay;
import '../settings/settings_parts.dart' show bigText;
import 'gap.dart';
import 'missing_saver.dart';
import 'statement.dart';
import 'statement_money.dart';

/// 不一樣的一筆：寫什麼、多少錢、哪一天，和可以做的事。
class DiffRow extends StatelessWidget {
  const DiffRow({
    super.key,
    required this.item,
    required this.ledgerId,
    required this.today,
    required this.lines,
    required this.mark,
    required this.booked,
    required this.canWrite,
    required this.likely,
    required this.opening,
    required this.onMark,
    required this.onAdd,
    required this.onOpen,
  });

  final DiffItem item;
  final String ledgerId, today;
  final List<int> lines;
  final DiffMark? mark;
  final Booked? booked;
  final bool canWrite, likely, opening;
  final ValueChanged<DiffMark?> onMark;
  final VoidCallback onAdd, onOpen;

  bool get _mismatch => item.kind == DiffKind.mismatch;

  String get _name {
    final text = item.kind == DiffKind.ledgerOnly
        ? item.ledgerText
        : item.statementText;
    return text.isEmpty ? trKey('uiReconcileItemNoText') : text;
  }

  /// 補記好了、帳上和銀行卻不完全一樣時，說清楚重新對帳會怎樣。
  String Function()? get _still {
    final money = booked;
    if (mark != DiffMark.added || money == null) return null;
    final off = leftover(item, money).abs();
    if (money.currency == 'TWD' && off == 0) return null;
    final (:currency, amount: value) = money;
    return () => currency == 'TWD'
        ? trKey('uiReconcileItemBookedOff', {
            'amount': exactMoney(value),
            'off': exactMoney(off),
          })
        : trKey('uiReconcileItemBookedForeign', {
            'amount': exactMoney(value, currency: currency),
          });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final flow = item.income ? ApFlow.income : ApFlow.expense;
    final sub = ApType.sub.copyWith(color: p.text2);
    final stacked = bigText(context);
    final amount = _mismatch
        ? null
        : ApMoney.flow(
            item.kind == DiffKind.ledgerOnly
                ? item.ledgerAmount
                : item.statementAmount,
            flow,
            cents: true,
          );
    final details = [
      shortDay(item.date, today),
      if (_mismatch && item.ledgerText.isNotEmpty)
        trKey('uiReconcileItemInLedger', {'text': item.ledgerText}),
      if (item.kind != DiffKind.ledgerOnly && item.line > 0)
        trKey('uiReconcileItemLine', {'line': originalLine(lines, item.line)}),
    ].join(' · ');
    // 處理過的淡一點，還沒看的才顯眼。字的對比仍然夠。
    final name = Text(
      _name,
      style: ApType.row.copyWith(color: mark == null ? p.text : p.text2),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (stacked || amount == null) ...[
                  name,
                  ?amount,
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: name),
                      const SizedBox(width: 12),
                      amount,
                    ],
                  ),
                Text(details, style: sub),
                if (_mismatch) _Compare(item: item, flow: flow),
              ],
            ),
          ),
          if (likely && mark == null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                trKey('uiReconcileItemLikely'),
                style: ApType.sub.copyWith(
                  color: p.accentText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          if (canWrite &&
              mark == null &&
              item.kind == DiffKind.statementOnly &&
              MissingSaver.pending(ledgerId, item))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                trKey('uiAppReconcileAddPending'),
                style: ApType.sub.copyWith(color: p.warn),
              ),
            ),
          if (_still case final still?)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: PlanText(still, style: sub),
            ),
          _actions(context),
        ],
      ),
    );
  }

  Widget _actions(BuildContext context) {
    final p = context.ap;
    final mark = this.mark;
    final open = _Named(
      spoken: trKey(
        _mismatch && canWrite
            ? 'uiReconcileItemFixOf'
            : 'uiReconcileItemOpenOf',
        {'name': _name},
      ),
      onPressed: opening ? null : onOpen,
      child: ApButton.outline(
        label: trKey(
          _mismatch && canWrite ? 'uiReconcileItemFix' : 'uiReconcileItemOpen',
        ),
        busy: opening,
        onPressed: onOpen,
      ),
    );
    final children = [
      if (canWrite && mark != null) ...[
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(ApIcons.check, size: 18, color: p.income),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                trKey(switch (mark) {
                  DiffMark.added => 'uiReconcileItemAdded',
                  DiffMark.fixed => 'uiReconcileItemFixed',
                  DiffMark.known => 'uiReconcileItemKnown',
                }),
                style: ApType.body.copyWith(
                  color: p.text2,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        _Named(
          spoken: trKey('uiReconcileItemUnmarkOf', {'name': _name}),
          onPressed: () => onMark(null),
          child: ApButton.text(
            label: trKey('uiReconcileItemUnmark'),
            onPressed: () => onMark(null),
          ),
        ),
      ] else ...[
        if (canWrite && item.kind == DiffKind.statementOnly)
          _Named(
            spoken: trKey('uiReconcileItemAddOf', {'name': _name}),
            onPressed: onAdd,
            child: ApButton.outline(
              label: trKey('uiReconcileItemAdd'),
              onPressed: onAdd,
            ),
          ),
        if (item.ledgerId.isNotEmpty) open,
        if (canWrite)
          _Named(
            spoken: trKey('uiReconcileItemMarkOf', {'name': _name}),
            onPressed: () => onMark(DiffMark.known),
            child: ApButton.text(
              label: trKey('uiReconcileItemMark'),
              onPressed: () => onMark(DiffMark.known),
            ),
          ),
      ],
    ];
    if (children.isEmpty) return const SizedBox(height: 4);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: children,
      ),
    );
  }
}

/// 每一列的按鈕都一樣，報讀時要說是哪一筆的。
class _Named extends StatelessWidget {
  const _Named({
    required this.spoken,
    required this.onPressed,
    required this.child,
  });

  final String spoken;
  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    enabled: onPressed != null,
    label: spoken,
    onTap: onPressed,
    excludeSemantics: true,
    child: child,
  );
}

/// 金額不同時的三個數字。網頁是一張表，手機並排，字放大時改成一行一個。
class _Compare extends StatelessWidget {
  const _Compare({required this.item, required this.flow});

  final DiffItem item;
  final ApFlow flow;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final off = item.effect;
    final cells = [
      (
        trKey('uiReconcileItemBank'),
        ApMoney.flow(item.statementAmount, flow, cents: true) as Widget,
      ),
      (
        trKey('uiReconcileItemLedger'),
        ApMoney.flow(item.ledgerAmount, flow, cents: true),
      ),
      (
        trKey('uiReconcileItemOff'),
        PlanText(
          () => trKey(
            off < 0 ? 'uiReconcileItemOffLess' : 'uiReconcileItemOffMore',
            {'amount': exactMoney(off.abs())},
          ),
          style: ApType.body.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
    ];
    final columns = [
      for (final (label, value) in cells)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: ApType.sub.copyWith(color: p.text2)),
            value,
          ],
        ),
    ];
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: p.surface2,
        borderRadius: BorderRadius.circular(ApCorner.control),
      ),
      child: bigText(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: columns,
            )
          // 金額很長時換到下一行，不縮小也不切掉。平板上靠在一起才好比較。
          : LayoutBuilder(
              builder: (context, box) => Wrap(
                spacing: box.maxWidth < 480 ? 24 : 64,
                runSpacing: 8,
                alignment: box.maxWidth < 480
                    ? WrapAlignment.spaceBetween
                    : WrapAlignment.start,
                children: columns,
              ),
            ),
    );
  }
}
