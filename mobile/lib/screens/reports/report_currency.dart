import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import 'report_words.dart' show clockText;

/// 沒有選過時，金額都換算成台幣。
const reportCurrency = 'TWD';

/// 金額用哪一個匯率換算、從哪裡來、什麼時候的。
@immutable
class ReportRate {
  const ReportRate(this.currency, this.source, this.at);

  static ReportRate? fromJson(Object? json) => json is! Map
      ? null
      : ReportRate(
          '${json['baseCurrency'] ?? ''}',
          '${json['source'] ?? ''}',
          DateTime.tryParse('${json['fetchedAt'] ?? ''}'),
        );

  final String currency, source;
  final DateTime? at;

  /// 沒見過的來源寫伺服器給的原文。
  String get sourceName => switch (source) {
    'identity' => trKey('featuresReportsRateSourceIdentity'),
    'manual' => trKey('featuresReportsRateSourceManual'),
    'exchangerate-api' => trKey('featuresReportsRateSourceApi'),
    'default' => trKey('featuresReportsRateSourceDefault'),
    _ => source,
  };
}

/// 可以選的幣別：台幣在最前面，其他照字母。[current] 一定在裡面。
List<String> currencyOptions(Iterable<String> available, String current) {
  final others = {...available, current}..remove(reportCurrency);
  return [reportCurrency, ...others.toList()..sort()];
}

/// 「以 USD 計算。匯率來源：…」。用台幣時不必換算，不寫。
class ReportRateNote extends StatelessWidget {
  const ReportRateNote(this.rate, {super.key});

  final ReportRate? rate;

  static bool shows(ReportRate? rate) =>
      rate != null && rate.currency != reportCurrency;

  @override
  Widget build(BuildContext context) {
    final rate = this.rate;
    if (rate == null || !shows(rate)) return const SizedBox.shrink();
    final at = rate.at;
    final time = at == null
        ? trKey('featuresReportsRateTimestampUnavailable')
        : clockText(LedgerClock.at(at));
    return Text(
      [
        trKey('uiReportsInCurrency', {'currency': rate.currency}),
        trKey('featuresReportsRateSource', {
          'source': rate.sourceName,
          'time': time,
        }),
      ].join(),
      key: const ValueKey('report-rate'),
      style: ApType.sub.copyWith(color: context.ap.text2),
    );
  }
}

/// 頂欄的「報表選項」：用哪一種幣別看。
class ReportOptionsButton extends StatelessWidget {
  const ReportOptionsButton({
    super.key,
    required this.currency,
    required this.available,
    required this.rate,
    required this.onCurrency,
  });

  final String currency;
  final List<String> available;
  final ReportRate? rate;
  final ValueChanged<String> onCurrency;

  @override
  Widget build(BuildContext context) => ApIconButton(
    icon: ApIcons.slidersHorizontal,
    label: trKey('uxReportOptions'),
    onPressed: () async {
      final picked = await apShowSheet<String>(
        context,
        title: trKey('uxReportOptions'),
        builder: (context) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ApSelect<String>(
                label: trKey('featuresReportsBaseCurrencyLabel'),
                helper: trKey('uiReportsCurrencyHint'),
                options: [
                  for (final code in currencyOptions(available, currency))
                    ApOption(code, code),
                ],
                value: currency,
                onChanged: (code) => Navigator.pop(context, code),
              ),
              if (ReportRateNote.shows(rate)) ...[
                const SizedBox(height: 12),
                ReportRateNote(rate),
              ],
            ],
          ),
        ),
      );
      if (picked != null) onCurrency(picked);
    },
  );
}
