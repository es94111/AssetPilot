import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'exact.dart';
import 'invest_actions.dart';
import 'invest_store.dart';
import 'invest_text.dart';
import 'plan_text.dart';
import 'recurring_plan.dart';
import 'section_slivers.dart';
import 'trade_filter.dart' show matchesStock;
import 'trade_summary.dart';

/// 定期定額：接下來要扣多少、每一個下次是什麼時候，可以直接暫停。
class PlansTab extends StatefulWidget {
  const PlansTab({super.key, required this.store, required this.query});

  final InvestStore store;
  final String query;

  @override
  State<PlansTab> createState() => _PlansTabState();
}

class _PlansTabState extends State<PlansTab> {
  /// 正在切換的那幾個，先顯示要變成的樣子。
  final _switching = <String, bool>{};

  InvestStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _store.need([_store.plans, _store.accounts]);
  }

  Future<void> _switch(RecurringPlan plan, bool active) async {
    if (_switching.containsKey(plan.id)) return;
    setState(() => _switching[plan.id] = active);
    await setPlanActive(context, plan, active);
    await _store.retry([_store.plans]);
    if (mounted) setState(() => _switching.remove(plan.id));
  }

  @override
  Widget build(BuildContext context) => InvestTabView(
    key: const ValueKey('invest-plans'),
    store: _store,
    sections: [_store.plans],
    slivers: _content,
  );

  List<Widget> _content(BuildContext context) {
    final all = _store.plans.data!;
    final readOnly = _store.readOnly;
    final able = !readOnly && (_store.portfolio.data?.stocks.isNotEmpty ?? true);
    if (all.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ApEmptyState(
            title: investText(readOnly ? 'NoPlansReadOnly' : 'NoPlans'),
            message: readOnly
                ? null
                : investText(able ? 'NoPlansHint' : 'NoPlansNoStock'),
            actionLabel: readOnly
                ? null
                : investText(able ? 'AddPlan' : 'AddStock'),
            onAction: () =>
                able ? addPlan(context, _store) : addStock(context, _store),
          ),
        ),
      ];
    }
    final plans = [
      for (final p in all)
        if (matchesStock(widget.query, p.name, p.symbol)) p,
    ];
    // 接下來最快要扣的排前面，暫停的在後面。
    final active = [for (final p in plans) if (p.active) p]
      ..sort((a, b) => _nextOf(a).compareTo(_nextOf(b)));
    final paused = [for (final p in plans) if (!p.active) p];
    return [
      SliverToBoxAdapter(child: _summary(context, all)),
      if (active.isNotEmpty) ...[
        SliverToBoxAdapter(child: SectionHeading(investText('PlansActive'))),
        _list(active),
      ],
      if (paused.isNotEmpty) ...[
        SliverToBoxAdapter(child: SectionHeading(investText('PlansPaused'))),
        _list(paused),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          sliver: SliverToBoxAdapter(
            child: InvestNote(investText('PausedHint')),
          ),
        ),
      ],
      if (!readOnly)
        SliverPadding(
          padding: const EdgeInsets.only(top: 16),
          sliver: SliverToBoxAdapter(
            child: Center(
              child: ApButton.outline(
                label: investText('AddPlan'),
                icon: ApIcons.plus,
                onPressed: () => addPlan(context, _store),
              ),
            ),
          ),
        ),
    ];
  }

  static DateTime _nextOf(RecurringPlan plan) => plan.next ?? DateTime(9999);

  Widget _list(List<RecurringPlan> plans) => CardListSliver(
    count: plans.length,
    row: (index) => _PlanRow(
      key: ValueKey(plans[index].id),
      plan: plans[index],
      today: _store.today,
      account: _store.accountName(plans[index].accountId),
      active: _switching[plans[index].id] ?? plans[index].active,
      onTap: _store.readOnly
          ? null
          : () => openPlan(context, _store, plans[index]),
      onSwitch: _store.readOnly || _switching.containsKey(plans[index].id)
          ? null
          : (on) => _switch(plans[index], on),
    ),
  );

  /// 接下來 30 天一共會扣多少，不同幣別分開寫。
  Widget _summary(BuildContext context, List<RecurringPlan> plans) {
    final p = context.ap;
    final totals = upcomingCost(plans, _store.today);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            investText('Next30Days'),
            style: ApType.body.copyWith(
              fontWeight: FontWeight.w500,
              color: p.text2,
            ),
          ),
          if (totals.isEmpty)
            Text(investText('NothingComing'), style: ApType.title)
          else
            for (final MapEntry(key: currency, value: total) in totals.entries)
              ApMoney.hero(
                total,
                currency: currency,
                style: ApType.amountLarge.copyWith(
                  fontSize: 40,
                  height: 46 / 40,
                ),
              ),
        ],
      ),
    );
  }
}

/// 從今天起 30 天內，使用中的定期定額會扣的金額，依幣別加總。
Map<String, num> upcomingCost(List<RecurringPlan> plans, DateTime today) {
  final until = DateTime(today.year, today.month, today.day + 30);
  final totals = <String, Exact>{};
  for (final plan in plans) {
    if (!plan.active) continue;
    var last = plan.lastGenerated;
    while (true) {
      final next = nextPlanDate(
        lastGenerated: last,
        startDate: plan.startDate,
        frequency: plan.frequency,
        onOrAfter: today,
      );
      if (next == null || !next.isBefore(until)) break;
      last = ymd(next);
      if (next.isBefore(today)) continue;
      totals[plan.currency] =
          (totals[plan.currency] ?? Exact.zero) + Exact.of(plan.amount);
    }
  }
  return {
    // 台幣寫在最前面。
    if (totals['TWD'] case final twd?) 'TWD': twd.toNum(),
    for (final MapEntry(:key, :value) in totals.entries)
      if (key != 'TWD') key: value.toNum(),
  };
}

class _PlanRow extends StatelessWidget {
  const _PlanRow({
    super.key,
    required this.plan,
    required this.today,
    required this.account,
    required this.active,
    required this.onTap,
    required this.onSwitch,
  });

  final RecurringPlan plan;
  final DateTime today;
  final String account;
  final bool active;
  final VoidCallback? onTap;
  final ValueChanged<bool>? onSwitch;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final name = plan.name.isEmpty ? plan.symbol : plan.name;
    final start = DateTime.tryParse(plan.startDate) ?? today;
    final next = plan.next;
    final sub = ApType.sub.copyWith(color: p.text2);
    final amount = amountsHidden.value
        ? hiddenAmount
        : costText(plan.amount, plan.currency);
    final stop = active ? stopText(plan, today) : null;
    final row = Row(
      children: [
        Expanded(
          child: MergeSemantics(
            child: Semantics(
              button: onTap != null,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: ApType.row.copyWith(
                          color: active ? p.text : p.text2,
                        ),
                      ),
                      Text(
                        '${planSchedule(plan.frequency, start)}・'
                        '${investText('EachTime', {'amount': amount})}',
                        style: ApType.body.copyWith(
                          fontWeight: FontWeight.w500,
                          color: active ? p.text : p.text2,
                        ),
                      ),
                      Text(
                        [
                          if (!active)
                            investText('Paused')
                          else if (next != null)
                            next.isBefore(today)
                                ? investText('NextSoon')
                                : investText('NextOn', {
                                    'date': dayText(next, today),
                                  }),
                          if (account.isNotEmpty) account,
                        ].join('・'),
                        style: sub,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Semantics(
          label: investText('PlanSwitch', {'name': name}),
          child: ApSwitch(value: active, onChanged: onSwitch),
        ),
        const SizedBox(width: 12),
      ],
    );
    if (stop == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: _StopNote(stop),
        ),
      ],
    );
  }
}

/// 最近沒有買進的原因，沒有問題時是 null。
String? stopText(RecurringPlan plan, DateTime today) {
  final since = DateTime.tryParse(plan.stopSince);
  final vars = {'date': since == null ? '' : shortDay(since, today)};
  return switch (plan.stopReason) {
    'account' => trKey('featuresStocksSettingsStopReasonsAccount', vars),
    'waiting' => trKey('featuresStocksSettingsStopReasonsWaiting', vars),
    'amount' => trKey('featuresStocksSettingsStopReasonsAmount', vars),
    'skipped' => trKey('featuresStocksSettingsStopReasonsSkipped', vars),
    'noPrice' => trKey('featuresStocksSettingsStopReasonsNoPrice', vars),
    _ => null,
  };
}

/// 最近沒有買進的提醒：琥珀底、三角形，和網頁相同。
class _StopNote extends StatelessWidget {
  const _StopNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.warnSoft,
        borderRadius: BorderRadius.circular(ApCorner.control),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(ApIcons.triangleAlert, size: 16, color: p.warn),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text, style: ApType.sub.copyWith(color: p.text)),
            ),
          ],
        ),
      ),
    );
  }
}
