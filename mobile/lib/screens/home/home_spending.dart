import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/charts/chart_parts.dart';
import '../../ui/charts/charts.dart';
import '../../ui/charts/segments.dart' show topSegments;
import '../../ui/ui.dart';
import '../transactions_screen.dart' show CashFlowType;
import 'home_actions.dart';
import 'home_cards.dart';
import 'home_data.dart';

/// 花在哪裡：前 5 名加其他，和上月同期比。可以換成看收入。
class HomeSpending extends StatefulWidget {
  const HomeSpending({
    super.key,
    required this.data,
    required this.hidden,
    required this.actions,
  });

  /// 還在讀的時候是 null。
  final HomeData? data;
  final bool hidden;
  final HomeActions actions;

  @override
  State<HomeSpending> createState() => _HomeSpendingState();
}

class _HomeSpendingState extends State<HomeSpending> {
  bool _income = false;

  /// 「其他 3 類」有沒有打開。
  bool _others = false;
  bool _table = false;

  @override
  void didUpdateWidget(HomeSpending old) {
    super.didUpdateWidget(old);
    // 換了月份，「其他」是另外幾類了。看支出或收入維持剛才選的。
    if (old.data?.month != widget.data?.month) _others = false;
  }

  String _money(num v) => widget.hidden ? hiddenAmount : formatMoney(v);
  String _name(HomeCategory c) =>
      c.name.isEmpty ? trKey('uiHomeUncategorized') : c.name;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    return ApCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ApCardHeader(
            padding: homeHeaderPadding,
            title: trKey('uiAppHomeSpending'),
            link: trKey('uiAppReports'),
            onLink: widget.actions.openReports,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: ApSegmented<bool>(
              options: [
                (false, trKey('featuresCommonExpense')),
                (true, trKey('featuresCommonIncome')),
              ],
              value: _income,
              onChanged: (value) => setState(() {
                _income = value;
                _others = false;
              }),
            ),
          ),
          if (data == null) const _Waiting() else ..._ranking(context, data),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  List<Widget> _ranking(BuildContext context, HomeData data) {
    final p = context.ap;
    final list = _income ? data.incomeCategories : data.expenseCategories;
    final items = [
      for (final c in list)
        ApSegment(
          id: c.id,
          name: _name(c),
          value: c.amount,
          color: categoryStyle(
            name: c.name,
            color: c.color,
            kind: _income ? 'income' : 'expense',
          ).color(p),
        ),
    ];
    final top = topSegments(items, p);
    if (top.isEmpty) {
      return [
        HomeEmptyLine(
          trKey(_income ? 'uiHomeSpendingEmptyIncome' : 'uiHomeSpendingEmpty'),
        ),
      ];
    }
    final byId = {for (final c in list) c.id: c};
    final named = {for (final s in top) ?s.id};
    final rest = [
      for (final c in list)
        if (!named.contains(c.id) && c.amount > 0) c,
    ]..sort((a, b) => b.amount.compareTo(a.amount));
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_conclusion(data) case final text?)
              Text(
                text,
                style: ApType.row.copyWith(fontWeight: FontWeight.w600),
              ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${trKey('uiChartTotal')} '
                  '${_money(_income ? data.income : data.expense)}',
                  style: ApType.body.copyWith(color: p.text2),
                ),
                ApChartButton(
                  label: trKey(
                    _table ? 'uiAppChartShowChart' : 'uiAppChartShowTable',
                  ),
                  onTap: () => setState(() => _table = !_table),
                ),
              ],
            ),
            if (_table)
              ApChartTableView(table: _shares(list), maxHeight: 320)
            else
              ExcludeSemantics(
                child: ApSegments(
                  items: items,
                  hidden: widget.hidden,
                  showList: false,
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 4),
      for (final s in top) ...[
        _CategoryRow(
          segment: s,
          change: _change(
            s.value,
            s.id == null
                ? rest.fold<num>(0, (sum, c) => sum + c.previous)
                : byId[s.id]!.previous,
          ),
          open: s.id == null ? _others : null,
          onTap: s.id == null
              ? () => setState(() => _others = !_others)
              : () => _open(byId[s.id]!),
        ),
        if (s.id == null)
          ApExpand(
            open: _others,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final c in rest)
                  _CategoryRow(
                    segment: ApSegment(
                      id: c.id,
                      name: _name(c),
                      value: c.amount,
                      color: s.color,
                    ),
                    inside: true,
                    change: _change(c.amount, c.previous),
                    onTap: () => _open(c),
                  ),
              ],
            ),
          ),
      ],
    ];
  }

  /// 每一類占多少，清單裡沒有寫。
  ApChartTable _shares(List<HomeCategory> list) {
    final rows = [
      for (final c in list)
        if (c.amount > 0) c,
    ]..sort((a, b) => b.amount.compareTo(a.amount));
    final total = rows.fold<num>(0, (sum, c) => sum + c.amount);
    String share(num part) =>
        '${(part * 100).toStringAsFixed(part < .0995 ? 1 : 0)}%';
    return ApChartTable(
      columns: [
        trKey('uiChartItem'),
        trKey('uiChartAmount'),
        trKey('uiChartShare'),
      ],
      rows: [
        for (final c in rows)
          [_name(c), _money(c.amount), share(c.amount / total)],
      ],
    );
  }

  /// 「比上月同期多花 2,963」，說法和算法與網頁相同。上個月沒有紀錄時不比。
  String? _conclusion(HomeData data) {
    final before = _income ? data.previousIncome : data.previousExpense;
    if (before == null || !data.hasPrevious) return null;
    // 日期在今天以後的支出不算，才是同一段期間。
    final now = _income ? data.income : data.expense - data.expenseAfterToday;
    final diff = now - before;
    if (diff.round() == 0) {
      return trKey(
        data.current ? 'uiHomeSpendingEqualSame' : 'uiHomeSpendingEqualLast',
      );
    }
    final key = switch ((_income, data.current, diff > 0)) {
      (false, true, true) => 'uiHomeSpendingExpenseMoreSame',
      (false, true, false) => 'uiHomeSpendingExpenseLessSame',
      (false, false, true) => 'uiHomeSpendingExpenseMoreLast',
      (false, false, false) => 'uiHomeSpendingExpenseLessLast',
      (true, true, true) => 'uiHomeSpendingIncomeMoreSame',
      (true, true, false) => 'uiHomeSpendingIncomeLessSame',
      (true, false, true) => 'uiHomeSpendingIncomeMoreLast',
      (true, false, false) => 'uiHomeSpendingIncomeLessLast',
    };
    return trKey(key, {'amount': _money(diff.abs())});
  }

  void _open(HomeCategory category) => widget.actions.openCategory(
    category,
    _income ? CashFlowType.income : CashFlowType.expense,
  );

  String _change(num now, num before) {
    if (before == 0) return trKey('uiHomeSpendingNew');
    final diff = now - before;
    if (diff.round() == 0) return trKey('uiHomeSpendingSame');
    return trKey(diff > 0 ? 'uiAppHomeRowMore' : 'uiAppHomeRowLess', {
      'amount': _money(diff.abs()),
    });
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.segment,
    required this.change,
    required this.onTap,
    this.open,
    this.inside = false,
  });

  final ApSegment segment;

  /// 和上個月比：「多 1,850」「上月沒有」。
  final String change;

  /// 「其他 3 類」打開了沒有；一般的分類是 null。
  final bool? open;

  /// 「其他」裡面的一類：往內縮，不再畫色塊。
  final bool inside;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final stacked = MediaQuery.textScalerOf(context).scale(16) >= 22;
    final name = open == null
        ? Text(segment.name, style: ApType.row)
        : Row(
            children: [
              Flexible(child: Text(segment.name, style: ApType.row)),
              const SizedBox(width: 4),
              Icon(
                open! ? ApIcons.chevronUp : ApIcons.chevronDown,
                size: 18,
                color: context.ap.text2,
              ),
            ],
          );
    final numbers = [
      Text(
        change,
        semanticsLabel: '${trKey('uiHomeSpendingVersus')} $change',
        style: ApType.sub.copyWith(color: context.ap.text2),
      ),
      ApMoney(segment.value, style: ApType.amountRow),
    ];
    return MergeSemantics(
      child: Semantics(
        button: true,
        expanded: open,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: ApLayout.touch),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                if (inside)
                  const SizedBox(width: 24)
                else ...[
                  ApSwatch(color: segment.color),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: stacked
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            name,
                            Wrap(
                              alignment: WrapAlignment.end,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 12,
                              children: numbers,
                            ),
                          ],
                        )
                      : name,
                ),
                if (!stacked)
                  for (final number in numbers) ...[
                    const SizedBox(width: 12),
                    number,
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 結論、合計、橫條和六列，和讀好的樣子差不多高。
class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: ApSkeleton(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          const ApBone(width: 190, height: 18),
          const SizedBox(height: 16),
          const ApBone(width: 110),
          const SizedBox(height: 18),
          const ApBone(height: 12),
          const SizedBox(height: 4),
          for (var i = 0; i < 6; i++)
            const SizedBox(
              height: ApLayout.touch,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [ApBone(width: 80), ApBone(width: 64)],
              ),
            ),
        ],
      ),
    ),
  );
}
