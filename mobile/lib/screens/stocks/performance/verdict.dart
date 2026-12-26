import 'package:material_ui/material_ui.dart';

import '../../../l10n.dart';
import '../../../ui/ui.dart';
import '../invest_text.dart';
import 'report.dart';

/// 頁首的一句話，以及自己和大盤各是多少。
class PerformanceVerdict extends StatelessWidget {
  const PerformanceVerdict({
    super.key,
    required this.report,
    required this.period,
  });

  final PerformanceReport report;
  final String period;

  static final _big = ApType.title.copyWith(fontSize: 28, height: 36 / 28);

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final soft = ApType.body.copyWith(color: p.text2);
    final benchmark = report.benchmark;
    final symbol = benchmark?.symbol ?? '';
    final mine = ratioPercent(report.twr);
    final theirs = benchmark != null && benchmark.available
        ? ratioPercent(benchmark.gain)
        : null;
    return Semantics(
      container: true,
      child: Column(
        key: const ValueKey('performance-verdict'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(period, style: soft.copyWith(fontWeight: FontWeight.w500)),
          _sentence(p, symbol),
          if (mine != null && theirs != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                trKey('uiInvestPerfCompare', {
                  'mine': _signed(mine),
                  'symbol': symbol,
                  'theirs': _signed(theirs),
                }),
                style: soft,
              ),
            ),
          if (benchmark != null && !benchmark.available)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                trKey(
                  benchmark.reason == 'fetch-failed'
                      ? 'uiInvestPerfBenchmarkFailed'
                      : 'uiInvestPerfBenchmarkMissing',
                  {'symbol': symbol},
                ),
                style: soft,
              ),
            ),
        ],
      ),
    );
  }

  Widget _sentence(ApPalette p, String symbol) {
    final (:kind, :value) = report.verdict;
    switch (kind) {
      case VerdictKind.more || VerdictKind.less:
        final more = kind == VerdictKind.more;
        return Text.rich(
          TextSpan(
            text: trKey(more ? 'uiInvestPerfMore' : 'uiInvestPerfLess', {
              'symbol': symbol,
            }),
            children: [
              TextSpan(
                text:
                    ' ${trKey('uiInvestPerfPoints', {'points': value.toStringAsFixed(1)})}',
                style: TextStyle(color: more ? p.up : p.down),
              ),
            ],
          ),
          style: _big,
        );
      case VerdictKind.same:
        return Text(trKey('uiInvestPerfSame', {'symbol': symbol}), style: _big);
      case VerdictKind.alone:
        return Wrap(
          spacing: 8,
          children: [
            Text(
              trKey(value < 0 ? 'uiInvestPerfLost' : 'uiInvestPerfEarned'),
              style: _big,
            ),
            ApMoney(
              value.abs(),
              currency: report.currency,
              symbol: true,
              style: _big,
              color: value == 0
                  ? null
                  : value < 0
                  ? p.down
                  : p.up,
            ),
          ],
        );
      case VerdictKind.unknown:
        return Text(trKey('uiInvestPerfUnknown'), style: _big);
    }
  }

  static String _signed(num value) =>
      '${value > 0
          ? '+'
          : value < 0
          ? '−'
          : ''}${formatPercent(value)}';
}

/// 缺收盤價的日子，最多列五筆。
class MissingPrices extends StatelessWidget {
  const MissingPrices(this.missing, {super.key});

  final List<({String symbol, String date})> missing;

  static const _few = 5;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final list = [
      for (final (:symbol, :date) in missing.take(_few))
        '$symbol（${date.replaceAll('-', '/')}）',
    ].join('、');
    return Semantics(
      container: true,
      child: Container(
        key: const ValueKey('performance-missing'),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: p.warnSoft,
          borderRadius: BorderRadius.circular(ApCorner.control),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(trKey('uiInvestPerfMissing'), style: ApType.body),
            Text(
              missing.length > _few
                  ? '$list${trKey('uiInvestPerfMissingMore', {'count': missing.length})}'
                  : list,
              style: ApType.sub.copyWith(color: p.text2),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一個報酬率加一句白話說明。
class PerformanceRates extends StatelessWidget {
  const PerformanceRates(this.report, {super.key});

  final PerformanceReport report;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final benchmark = report.benchmark;
    Widget rate(String label, num? ratio, String hint, [String? note]) {
      final percent = ratioPercent(ratio);
      final small = ApType.sub.copyWith(color: p.text2);
      return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: ApType.row.copyWith(fontWeight: FontWeight.w600),
              ),
              if (percent == null)
                const MissingValue(style: ApType.amountMid)
              else
                ApChange(percent: percent, style: ApType.amountMid),
              Text(hint, style: small),
              if (note != null) Text(note, style: small),
            ],
          ),
        ),
      );
    }

    return ApCard(
      key: const ValueKey('performance-rates'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(trKey('uiInvestPerfRates'), style: ApType.section),
          ),
          rate(
            trKey('uiInvestPerfTwr'),
            report.twr,
            trKey('uiInvestPerfTwrHint'),
            report.twrIncomplete ? trKey('uiInvestPerfIncomplete') : null,
          ),
          rate(
            trKey('uiInvestPerfXirr'),
            report.xirr,
            trKey('uiInvestPerfXirrHint'),
            report.xirr == null ? trKey('uiInvestPerfXirrMissing') : null,
          ),
          rate(
            trKey('uiInvestPerfBenchmark', {'symbol': benchmark?.symbol ?? ''}),
            benchmark != null && benchmark.available ? benchmark.gain : null,
            trKey('uiInvestPerfBenchmarkHint'),
          ),
        ],
      ),
    );
  }
}
