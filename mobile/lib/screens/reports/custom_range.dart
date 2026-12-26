import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart';
import 'report_model.dart';
import 'report_words.dart';

/// 自訂的起訖日，先放進目前看的這一段。取消時是 null。
///
/// [check] 說明這兩天為什麼不能用，可以用時回傳 null。[last] 是最晚能選哪一天。
Future<ReportRange?> pickCustomRange(
  BuildContext context, {
  required String title,
  required String doneLabel,
  required ReportRange initial,
  required String today,
  required String? Function(ReportRange range) check,
  String? hint,
  String? last,
}) => apShowSheet<ReportRange>(
  context,
  title: title,
  builder: (_) => _CustomRange(
    doneLabel: doneLabel,
    initial: initial,
    today: today,
    check: check,
    hint: hint,
    last: last,
  ),
);

class _CustomRange extends StatefulWidget {
  const _CustomRange({
    required this.doneLabel,
    required this.initial,
    required this.today,
    required this.check,
    required this.hint,
    required this.last,
  });

  final String doneLabel, today;
  final ReportRange initial;
  final String? Function(ReportRange range) check;
  final String? hint, last;

  @override
  State<_CustomRange> createState() => _CustomRangeState();
}

class _CustomRangeState extends State<_CustomRange> {
  late String _from = widget.initial.from, _to = widget.initial.to;

  Future<void> _pick(String now, ValueChanged<String> onPicked) async {
    final last = widget.last;
    final day = await apPickDate(
      context,
      initial: DateTime.parse(now),
      last: last == null ? null : DateTime.parse(last),
      today: DateTime.parse(widget.today),
    );
    if (day != null && mounted) setState(() => onPicked(isoDay(day)));
  }

  @override
  Widget build(BuildContext context) {
    final range = ReportRange(_from, _to);
    final error = widget.check(range);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.hint case final hint?) ...[
            Text(hint, style: ApType.body.copyWith(color: context.ap.text2)),
            const SizedBox(height: 12),
          ],
          PlanPick(
            label: trKey('uiTxFrom'),
            value: fullDay(_from, widget.today),
            icon: ApIcons.calendarDays,
            onTap: () => unawaited(_pick(_from, (day) => _from = day)),
          ),
          const SizedBox(height: 16),
          PlanPick(
            label: trKey('uiTxTo'),
            value: fullDay(_to, widget.today),
            icon: ApIcons.calendarDays,
            error: error,
            onTap: () => unawaited(_pick(_to, (day) => _to = day)),
          ),
          const SizedBox(height: 20),
          ApButton(
            label: widget.doneLabel,
            large: true,
            onPressed: error == null
                ? () => Navigator.pop(context, range)
                : null,
          ),
        ],
      ),
    );
  }
}
