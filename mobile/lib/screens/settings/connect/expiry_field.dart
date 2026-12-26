import 'package:flutter/widgets.dart';

import '../../../l10n.dart';
import '../../../ui/ui.dart';
import '../../plan/plan_widgets.dart' show PlanPick;
import 'connect_words.dart';

/// 可以用多久的選擇。[custom] 時才用 [date]。
enum Period { keep, none, days30, days90, days365, custom }

class Term {
  const Term(this.period, this.date);

  /// 自己選日期時，先放 90 天後。
  factory Term.start(Period period) =>
      Term(period, connectNow().add(const Duration(days: 90)));

  final Period period;
  final DateTime date;

  DateTime get _end => DateTime(date.year, date.month, date.day, 23, 59, 59);

  /// 自己選的日期要在今天以後。
  bool get valid => period != Period.custom || _end.isAfter(connectNow());

  /// 送給伺服器的到期時間，沒有期限時是 null。自己選日期時，用到那天結束。
  String? get expiresAt {
    final at = switch (period) {
      Period.keep || Period.none => null,
      Period.days30 => connectNow().add(const Duration(days: 30)),
      Period.days90 => connectNow().add(const Duration(days: 90)),
      Period.days365 => connectNow().add(const Duration(days: 365)),
      Period.custom => _end,
    };
    if (at == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      at.millisecondsSinceEpoch,
      isUtc: true,
    ).toIso8601String();
  }
}

/// 選可以用多久。常用的直接選，需要特定日期時才填。
class ExpiryField extends StatelessWidget {
  const ExpiryField({
    super.key,
    required this.term,
    required this.onChanged,
    this.now,
    this.canBeNone = true,
    this.error,
  });

  final Term term;
  final ValueChanged<Term> onChanged;

  /// 修改時，現在的期限怎麼寫，放在第一個選項。
  final String? now;
  final bool canBeNone;
  final String? error;

  Future<void> _pick(BuildContext context) async {
    final today = connectNow();
    final date = await apPickDate(
      context,
      initial: term.date,
      first: today,
      today: today,
      shortcuts: false,
    );
    if (date != null) onChanged(Term(Period.custom, date));
  }

  @override
  Widget build(BuildContext context) {
    final never = trKey('uiApiNoExpiry');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ApSelect<Period>(
          label: trKey('uiApiPeriod'),
          value: term.period,
          options: [
            if (now != null) ApOption(Period.keep, now!),
            if (canBeNone && now != never) ApOption(Period.none, never),
            ApOption(Period.days30, trKey('uiApiDays30')),
            ApOption(Period.days90, trKey('uiApiDays90')),
            ApOption(Period.days365, trKey('uiApiDays365')),
            ApOption(Period.custom, trKey('uiApiCustom')),
          ],
          onChanged: (period) => onChanged(Term(period, term.date)),
        ),
        if (term.period == Period.custom) ...[
          const SizedBox(height: 16),
          PlanPick(
            label: trKey('uiApiUntil'),
            value: '${term.date.year}/${term.date.month}/${term.date.day}',
            icon: ApIcons.calendar,
            error: error,
            onTap: () => _pick(context),
          ),
        ],
      ],
    );
  }
}
