import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/charts/charts.dart';
import '../../ui/ui.dart';
import '../ledger_title.dart';
import '../plan/plan_widgets.dart';
import 'heatmap_source.dart';
import 'no_rate_card.dart';
import 'report_currency.dart';
import 'report_links.dart';
import 'report_model.dart';
import 'report_words.dart';

/// 一整年每天的收支：支出和收入各一張，最近一年或近五年的某一年。
class ReportHeatmapScreen extends StatefulWidget {
  const ReportHeatmapScreen({super.key, this.currency = reportCurrency});

  /// 從報表點進來時，沿用報表選的幣別。
  final String currency;

  @override
  State<ReportHeatmapScreen> createState() => _ReportHeatmapScreenState();
}

class _ReportHeatmapScreenState extends State<ReportHeatmapScreen> {
  late final _source = HeatmapSource(widget.currency);

  @override
  void initState() {
    super.initState();
    _source.start();
  }

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _source,
    builder: (context, _) => ApScaffold(
      titleWidget: LedgerPageTitle(trKey('uiReportsViewHeatmap')),
      actions: [
        ReportOptionsButton(
          currency: _source.currency,
          available: _source.currencies,
          rate: _source.data?.expense.rate,
          onCurrency: (currency) => _source.show(currency: currency),
        ),
        const ApHideAmountsButton(),
      ],
      body: LayoutBuilder(builder: _body),
    ),
  );

  Widget _body(BuildContext context, BoxConstraints box) {
    final side = ((box.maxWidth - ApLayout.content) / 2).clamp(
      0.0,
      double.infinity,
    );
    final view = _source.data;
    final children = [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: ApSelect<int>(
            label: trKey('featuresReportsHeatmapRangeLabel'),
            value: _source.year,
            options: [
              ApOption(
                HeatmapSource.rolling,
                trKey('featuresReportsHeatmapRollingYear'),
              ),
              for (final year in heatmapYears(_source.today))
                ApOption(
                  year,
                  trKey('featuresReportsHeatmapYearOption', {'year': year}),
                ),
            ],
            onChanged: (year) => _source.show(year: year),
          ),
        ),
      ),
      if (view == null && rateMissing(_source.error))
        NoRateCard(
          currency: _source.currency,
          onTwd: () => _source.show(currency: reportCurrency),
        )
      else if (view == null && _source.error != null)
        PlanFailed(error: _source.error, onRetry: _source.load)
      else if (view == null)
        for (var i = 0; i < 2; i++) const _Loading()
      else ...[
        if (_source.error != null)
          PlanStale(
            error: _source.error,
            at: _source.savedAt,
            onRetry: _source.loading ? null : _source.load,
          ),
        if (ReportRateNote.shows(view.expense.rate))
          ReportRateNote(view.expense.rate),
        for (final kind in ReportKind.values)
          _YearCard(
            // 換了範圍，之前選的那一天就不算了。
            key: ValueKey((kind, view.year, view.currency)),
            view: view,
            kind: kind,
            updating: _source.loading,
          ),
      ],
    ];
    return ApRefresh(
      onRefresh: _source.load,
      child: ListView.separated(
        key: const PageStorageKey('report-heatmap'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          side + 16,
          8,
          side + 16,
          ApScaffold.bottomPadding(context),
        ),
        itemCount: children.length,
        separatorBuilder: (_, _) => const SizedBox(height: 16),
        itemBuilder: (_, index) => children[index],
      ),
    );
  }
}

/// 一種收支的一整年。點一天看金額，下面一直留著那一天和「看這天」。
class _YearCard extends StatefulWidget {
  const _YearCard({
    super.key,
    required this.view,
    required this.kind,
    required this.updating,
  });

  final HeatmapView view;
  final ReportKind kind;
  final bool updating;

  @override
  State<_YearCard> createState() => _YearCardState();
}

class _YearCardState extends State<_YearCard> {
  String? _picked;

  void _open(String date) => openTransactions(
    context,
    reportFilter(widget.kind, ReportRange(date, date)),
  );

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final income = widget.kind == ReportKind.income;
    final data = income ? view.income : view.expense;
    return ApCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              trKey(
                income ? 'uiReportsHeatmapIncome' : 'uiReportsHeatmapExpense',
              ),
              style: ApType.section,
            ),
          ),
          const SizedBox(height: 6),
          ValueListenableBuilder(
            valueListenable: amountsHidden,
            builder: (context, hidden, _) => ApYearHeatmap(
              from: view.range.from,
              to: view.range.to,
              today: view.today,
              amounts: data.daily,
              total: data.total,
              income: income,
              currency: view.currency,
              hidden: hidden,
              picked: _picked,
              state: widget.updating
                  ? const ApChartState.loading()
                  : const ApChartState.ready(),
              onSelected: (date) => setState(() => _picked = date),
              onOpenDay: _open,
            ),
          ),
          _foot(context, data.daily, income),
        ],
      ),
    );
  }

  /// 選好的那一天；還沒選時是最多的那一天。
  Widget _foot(BuildContext context, Map<String, num> daily, bool income) {
    final p = context.ap;
    final shown =
        _picked ??
        (daily.isEmpty
            ? null
            : daily.keys.reduce(
                (a, b) =>
                    daily[b]! > daily[a]! ||
                        daily[b] == daily[a] && b.compareTo(a) < 0
                    ? b
                    : a,
              ));
    if (shown == null) return const SizedBox(height: 12);
    final amount = daily[shown];
    final name = fullDay(shown, widget.view.today);
    final soft = ApType.body.copyWith(color: p.text2);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: ApLayout.touch),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            liveRegion: _picked != null,
            child: MergeSemantics(
              child: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    _picked == null ? '${trKey('uiReportsMost')} $name' : name,
                    key: ValueKey('heat-day-${widget.kind.name}'),
                    style: soft,
                  ),
                  if (amount == null)
                    Text(
                      trKey(
                        shown.compareTo(widget.view.today) > 0
                            ? 'uiChartNotYet'
                            : income
                            ? 'uiChartNoIncome'
                            : 'uiChartNoSpend',
                      ),
                      style: soft,
                    )
                  else
                    ApMoney(
                      amount,
                      currency: widget.view.currency,
                      style: ApType.amountRow,
                    ),
                ],
              ),
            ),
          ),
          if (amount != null)
            ApLink(
              label: trKey('uiHomeHeatmapOpen'),
              semanticsLabel: '$name，${trKey('uiHomeHeatmapOpen')}',
              onTap: () => _open(shown),
            ),
        ],
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const ApCard(
    child: ApSkeleton(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ApBone(width: 110, height: 18),
          SizedBox(height: 18),
          ApBone(height: 300, radius: 12),
        ],
      ),
    ),
  );
}
