import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../reports/report_words.dart' show shortDay;
import '../settings/settings_notice.dart';
import '../settings/settings_parts.dart' show bigText;
import 'reconcile_parts.dart';
import 'statement.dart';

/// 前五筆和總數。送出以前讓人看得出日期、方向、金額有沒有讀對。
class StatementPreview extends StatelessWidget {
  const StatementPreview({super.key, required this.rows, required this.today});

  /// 讀得懂的，至少一筆。
  final List<StatementRow> rows;
  final String today;

  static const _shown = 5;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    var from = rows.first.date, to = from, income = 0;
    for (final row in rows) {
      if (row.date.compareTo(from) < 0) from = row.date;
      if (row.date.compareTo(to) > 0) to = row.date;
      if (row.amount > 0) income++;
    }
    final stacked = bigText(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: 1, color: p.line),
        const SizedBox(height: 16),
        Semantics(
          header: true,
          child: Text(
            trKey('uiReconcilePreviewTitle', {'count': rows.length}),
            style: ApType.section,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          trKey('uiReconcilePreviewSummary', {
            'range': periodText(from, to, today),
            'income': income,
            'expense': rows.length - income,
          }),
          style: ApType.body.copyWith(color: p.text2),
        ),
        const SizedBox(height: 4),
        for (final row in rows.take(_shown))
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: _line(context, row, stacked),
            ),
          ),
        const SizedBox(height: 4),
        Text(
          trKey('uiReconcilePreviewCheck'),
          style: ApType.sub.copyWith(color: p.text2),
        ),
      ],
    );
  }

  Widget _line(BuildContext context, StatementRow row, bool stacked) {
    final date = Text(
      shortDay(row.date, today),
      style: ApType.sub.copyWith(color: context.ap.text2),
    );
    final text = Text(
      row.description.isEmpty
          ? trKey('uiReconcileItemNoText')
          : row.description,
      style: ApType.body,
    );
    final amount = ApMoney.flow(
      row.amount.abs(),
      row.amount > 0 ? ApFlow.income : ApFlow.expense,
      cents: true,
    );
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [date, text, amount],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48),
          child: date,
        ),
        const SizedBox(width: 8),
        Expanded(child: text),
        const SizedBox(width: 12),
        amount,
      ],
    );
  }
}

/// 看不懂的列，要確認不是交易才略過。
class BadRowsNotice extends StatelessWidget {
  const BadRowsNotice({
    super.key,
    required this.rows,
    required this.skip,
    required this.onSkip,
  });

  final List<StatementRow> rows;
  final bool skip;
  final ValueChanged<bool> onSkip;

  static const _shown = 5;
  static final _digits = RegExp(r'\d[\d,.]*');

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: amountsHidden,
    builder: (context, hidden, _) => SettingNotice(
      '${trKey('uiReconcilePreviewBadTitle', {'count': rows.length})}\n'
      '${trKey('uiReconcilePreviewBadHint')}',
      action: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          for (final row in rows.take(_shown)) _line(row, hidden),
          if (rows.length > _shown)
            Text(
              trKey('uiReconcilePreviewBadMore', {
                'count': rows.length - _shown,
              }),
              style: ApType.sub,
            ),
          _SkipBox(
            label: trKey('uiReconcilePreviewSkipBad', {'count': rows.length}),
            value: skip,
            onChanged: onSkip,
          ),
        ],
      ),
    ),
  );

  /// 還不知道哪一格是金額，隱藏金額時所有數字都遮起來。
  Widget _line(StatementRow row, bool hidden) {
    final why = trKey(
      switch (row.problem) {
        RowProblem.date => 'uiReconcilePreviewBadDate',
        RowProblem.extra => 'uiReconcilePreviewBadExtra',
        _ => 'uiReconcilePreviewBadAmount',
      },
      {'line': row.line},
    );
    final raw = hidden ? row.raw.replaceAll(_digits, hiddenAmount) : row.raw;
    return Text(
      '$why$raw',
      semanticsLabel: hidden
          ? '$why${raw.replaceAll(hiddenAmount, trKey('uiAppAmountHidden'))}'
          : null,
      style: ApType.sub,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _SkipBox extends StatelessWidget {
  const _SkipBox({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => onChanged(!value),
        borderRadius: BorderRadius.circular(ApCorner.control),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: ApLayout.touch),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: Checkbox.adaptive(
                  value: value,
                  activeColor: context.ap.accent,
                  checkColor: context.ap.onAccent,
                  onChanged: (next) => onChanged(next ?? false),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(label, style: ApType.body)),
            ],
          ),
        ),
      ),
    ),
  );
}
