import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/insight_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../reports/export_file.dart';
import '../reports/report_words.dart' show rangeText;
import 'invest_store.dart';
import 'invest_text.dart';
import 'performance/cards.dart';
import 'performance/filters.dart';
import 'performance/flows.dart';
import 'performance/report.dart';
import 'performance/source.dart';
import 'performance/verdict.dart';
import 'section_slivers.dart';

/// 投資績效：先說比大盤多賺或少賺多少，再給圖和數字。算法都在伺服器。
class PerformanceTab extends StatefulWidget {
  const PerformanceTab({super.key, required this.store, this.onHoldings});

  final InvestStore store;

  /// 還沒有股票時，回持股加入第一檔。
  final VoidCallback? onHoldings;

  @override
  State<PerformanceTab> createState() => _PerformanceTabState();
}

class _PerformanceTabState extends State<PerformanceTab> {
  final _source = PerformanceSource();
  bool _exporting = false;

  InvestStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _store.need([_store.portfolio]);
    _store.addListener(_start);
    _start();
  }

  @override
  void dispose() {
    _store.removeListener(_start);
    _source.dispose();
    super.dispose();
  }

  /// 沒有股票就不用請伺服器查股價。
  void _start() {
    if (_store.portfolio.data?.stocks.isNotEmpty ?? false) _source.start();
  }

  Future<void> _export(String format) async {
    final query = _source.query;
    setState(() => _exporting = true);
    await exportFile(
      context,
      types: const ['csv', 'spreadsheetml'],
      download: () => ApiClient.instance.exportPerformance(
        market: query.market,
        from: query.range.from,
        to: query.range.to,
        currency: query.currency,
        format: format,
      ),
    );
    if (mounted) setState(() => _exporting = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _source,
    builder: (context, _) => LayoutBuilder(
      builder: (context, box) => InvestTabView(
        key: const ValueKey('invest-performance'),
        store: _store,
        sections: [_store.portfolio],
        onRefresh: () => Future.wait([
          _store.refresh(),
          if (_store.portfolio.data?.stocks.isNotEmpty ?? false) _source.load(),
        ]),
        slivers: (context) => _content(
          context,
          box.maxWidth >= 700 &&
              MediaQuery.textScalerOf(context).scale(16) < 22,
        ),
      ),
    ),
  );

  List<Widget> _content(BuildContext context, bool wide) {
    if (_store.portfolio.data!.stocks.isEmpty) {
      final able = !_store.readOnly;
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ApEmptyState(
            title: trKey('uiInvestPerfEmpty'),
            message: able ? trKey('uiInvestPerfEmptyHint') : null,
            actionLabel: able && widget.onHoldings != null
                ? trKey('uiInvestDivToHoldings')
                : null,
            onAction: widget.onHoldings,
          ),
        ),
      ];
    }
    final view = _source.view;
    return [
      _padded(
        PerformanceFilters(source: _source, wide: wide),
        const EdgeInsets.only(top: 12),
      ),
      if (view != null)
        ..._report(context, view, wide)
      else if (_source.failed)
        SliverFillRemaining(
          hasScrollBody: false,
          child: InvestErrorState(error: _source.error!, onRetry: _source.load),
        )
      else
        _padded(const _Loading(), const EdgeInsets.only(top: 20)),
    ];
  }

  static Widget _padded(Widget child, [EdgeInsets more = EdgeInsets.zero]) =>
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16) + more,
        sliver: SliverToBoxAdapter(child: child),
      );

  List<Widget> _report(BuildContext context, PerformanceView view, bool wide) {
    final PerformanceView(:query, :report) = view;
    final today = _source.today;
    final period = query.period == PerformancePeriod.custom
        ? rangeText(query.range, today)
        : periodLong(query.period);
    final updating = _source.loading;
    final trend = PerformanceTrend(report: report, updating: updating);
    final rates = PerformanceRates(report);
    final breakdown = PerformanceBreakdown(report);
    final options = _options(period);
    // 換條件時舊的內容變淡留著，讀好再換掉。
    Widget fade(Widget child) => AnimatedOpacity(
      opacity: _source.stale ? .5 : 1,
      duration: apTime(context, ApTime.toggle),
      child: IgnorePointer(ignoring: _source.stale, child: child),
    );
    Widget column(List<Widget> cards) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, card) in cards.indexed) ...[
          if (index > 0) const SizedBox(height: 12),
          card,
        ],
      ],
    );
    return [
      if (_source.error != null)
        _padded(
          InvestNote(
            trKey('uiAppTxRefreshFailed'),
            icon: ApIcons.cloudOff,
            action: trKey('uiAppRetry'),
            onAction: _source.load,
          ),
        ),
      _padded(
        fade(PerformanceVerdict(report: report, period: period)),
        const EdgeInsets.fromLTRB(4, 16, 4, 16),
      ),
      if (report.missing.isNotEmpty)
        _padded(
          fade(MissingPrices(report.missing)),
          const EdgeInsets.only(bottom: 12),
        ),
      _padded(
        wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 6,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        fade(column([trend, breakdown])),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(flex: 5, child: column([fade(rates), options])),
                ],
              )
            : column([
                fade(column([trend, rates, breakdown])),
                options,
              ]),
      ),
      ...performanceFlows(
        context,
        key: ValueKey(query),
        report: report,
        today: _store.today,
        nameOf: (flow) {
          final name = _store.stock(flow.stockId)?.name ?? '';
          return name.isEmpty ? flow.symbol : name;
        },
      ),
    ];
  }

  /// 換算成哪一種幣別，和匯出。匯出的檔案也會一起換算。
  Widget _options(String period) {
    final able = !_exporting && _source.view != null && !_source.stale;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ApSelect<String>(
          label: trKey('uiInvestPerfConvert'),
          helper: trKey('uiInvestPerfConvertHint'),
          value: _source.currency,
          options: [
            ApOption('', trKey('uiInvestPerfNoConvert')),
            for (final code in _source.currencies) ApOption(code, code),
          ],
          onChanged: (code) => _source.show(currency: code),
        ),
        const SizedBox(height: 12),
        ApCard.rows(
          rows: [
            for (final (format, label) in [
              ('csv', trKey('uiInvestListExport')),
              ('xlsx', trKey('uiInvestPerfExportXlsx')),
            ])
              ApRow(
                leading: Icon(
                  ApIcons.download,
                  size: 22,
                  color: context.ap.text2,
                ),
                title: label,
                subtitle: period,
                chevron: true,
                onTap: able ? () => unawaited(_export(format)) : null,
              ),
          ],
          dividerInset: 50,
        ),
      ],
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => ApSkeleton(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ApBone(width: 80),
        const SizedBox(height: 12),
        const ApBone(width: 260, height: 32, radius: 10),
        const SizedBox(height: 24),
        for (var i = 0; i < 2; i++) ...[
          const ApCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ApBone(width: 130, height: 18),
                SizedBox(height: 18),
                ApBone(height: 200, radius: 12),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    ),
  );
}
