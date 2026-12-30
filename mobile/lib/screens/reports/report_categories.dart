import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/charts/chart_parts.dart'
    show ApChartButton, ApChartTable, ApChartTableView, ApSwatch;
import '../../ui/charts/charts.dart';
import '../../ui/charts/segments.dart' show topSegments;
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart';
import 'report_data.dart';
import 'report_links.dart';
import 'report_model.dart';
import 'report_source.dart';
import 'report_words.dart';

/// 花在哪裡：前五名加其他。點一列看子分類，再點看對應的交易。
class ReportCategories extends StatefulWidget {
  const ReportCategories(this.view, {super.key});

  final ReportView view;

  @override
  State<ReportCategories> createState() => _ReportCategoriesState();
}

class _ReportCategoriesState extends State<ReportCategories> {
  static const _other = '';
  final _open = <String>{};

  bool _table = false;

  /// 展開「其他 3 類」時，裡面那個也叫「其他」的一起展開，不用再按一次。
  void _toggleOther(List<ReportGroup> rest) => setState(() {
    if (_open.remove(_other)) return;
    _open.addAll([
      _other,
      for (final group in rest)
        if (isVague(group.name)) group.id,
    ]);
  });

  void _toggle(String id) => setState(() {
    if (!_open.remove(id)) _open.add(id);
  });

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final view = widget.view;
    final ReportView(:data, :kind) = view;
    final comparison = data.comparison;
    final groups = {for (final g in groupCategories(data.categories)) g.id: g};
    final items = [
      for (final group in groups.values)
        ApSegment(
          id: group.id,
          name: groupName(group.name),
          value: group.total,
          color: categoryStyle(
            name: group.name,
            color: group.color,
            kind: kind.name,
          ).color(p),
        ),
    ];
    final top = topSegments(items, p);
    final named = {for (final s in top) ?s.id};
    // 本期有先記到未來的收支時，這一列寫的是整段的金額，和同期相減會不準，不寫。
    final before = comparison == null || !identical(view.aligned, data)
        ? null
        : {
            for (final move in categoryMoves(data.categories, comparison))
              move.id: move.before,
          };
    final total = sumOf(groups.values.map((group) => group.total));
    final reason = reasonOf(view);
    final rows = <Widget>[];
    for (final segment in top) {
      if (segment.id case final id?) {
        rows.add(_group(groups[id]!, total, before, segment.color, reason));
        continue;
      }
      final rest = [
        for (final group in groups.values)
          if (!named.contains(group.id)) group,
      ];
      final open = _open.contains(_other);
      rows.add(
        _opens(
          open: open,
          rows: () => [
            for (final group in rest)
              _group(group, total, before, null, reason),
          ],
          row: _CategoryRow(
            currency: view.currency,
            name: segment.name,
            detail: _inside(rest, reason),
            amount: segment.value,
            share: segment.value / total,
            color: segment.color,
            before: before == null
                ? null
                : sumOf(rest.map((group) => before[group.id] ?? 0)),
            than: _than,
            open: open,
            onTap: () => _toggleOther(rest),
          ),
        ),
      );
    }
    return ApCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 12, 0),
            // 字放大時「看表格」換到下一行，不擠標題。
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    trKey(
                      kind == ReportKind.expense
                          ? 'uiHomeSpendingTitle'
                          : 'uiReportsIncomeTitle',
                    ),
                    style: ApType.section,
                  ),
                ),
                ApChartButton(
                  label: trKey(
                    _table ? 'uiChartShowChart' : 'uiChartShowTable',
                  ),
                  onTap: () => setState(() => _table = !_table),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: MergeSemantics(
              child: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    trKey('uiChartTotal'),
                    style: ApType.body.copyWith(color: p.text2),
                  ),
                  ApMoney(
                    total,
                    key: const ValueKey('report-categories-total'),
                    currency: view.currency,
                    style: ApType.amountRow,
                  ),
                ],
              ),
            ),
          ),
          if (_table)
            _tableOf(groups.values, total)
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: ExcludeSemantics(
                child: ApSegments(items: items, showList: false),
              ),
            ),
            for (final (index, row) in rows.indexed) ...[
              if (index > 0) const _Line(),
              row,
            ],
          ],
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  /// 每一類都列出來，不併成「其他」。
  Widget _tableOf(Iterable<ReportGroup> groups, num total) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: ValueListenableBuilder(
      valueListenable: amountsHidden,
      builder: (context, _, _) => ApChartTableView(
        maxHeight: 480,
        table: ApChartTable(
          columns: [
            trKey('uiChartItem'),
            trKey('uiChartAmount'),
            trKey('uiChartShare'),
          ],
          rows: [
            for (final group in groups)
              [
                groupName(group.name),
                planMoney(group.total, currency: widget.view.currency),
                shareText(group.total / total),
              ],
          ],
        ),
      ),
    ),
  );

  String get _than {
    final comparison = widget.view.data.comparison;
    return comparison == null
        ? ''
        : thanText(widget.view.range, comparison, widget.view.today);
  }

  static String? _inside(List<ReportGroup> groups, String? reason) {
    final names = insideOf(groups, reason);
    return names.isEmpty ? null : names.join('、');
  }

  /// 一列和底下展開的內容算同一項，收起來時才不會多一條線。
  static Widget _opens({
    required Widget row,
    required bool open,
    required List<Widget> Function() rows,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      row,
      ApExpand(
        open: open,
        child: Builder(
          builder: (_) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final row in rows()) ...[const _Line(), row],
            ],
          ),
        ),
      ),
    ],
  );

  Widget _group(
    ReportGroup group,
    num total,
    Map<String, num>? before,
    Color? color,
    String? reason,
  ) {
    final view = widget.view;
    final name = groupName(group.name);
    // 只有一個子分類時展開也是同一個數字，直接看交易。
    final only = group.children.length == 1 ? group.children.single : null;
    final open = only == null && _open.contains(group.id);
    void see([ReportChild? child]) => openTransactions(
      context,
      reportFilter(view.kind, view.range, group: group, child: child),
    );
    final row = _CategoryRow(
      currency: view.currency,
      name: name,
      detail: only != null
          ? (only.direct || only.name == name ? null : only.name)
          : isVague(group.name)
          ? _inside([group], reason)
          : null,
      amount: group.total,
      share: group.total / total,
      color: color,
      indent: color == null,
      before: before == null ? null : before[group.id] ?? 0,
      than: _than,
      open: only == null ? open : null,
      onTap: () => only == null ? _toggle(group.id) : see(only),
    );
    if (only != null) return row;
    return _opens(
      row: row,
      open: open,
      rows: () => [
        for (final child in group.children)
          _ChildRow(
            currency: view.currency,
            name: child.direct
                ? trKey('uiReportsDirect', {'name': name})
                : groupName(child.name),
            amount: child.total,
            onTap: () => see(child),
          ),
        Padding(
          padding: const EdgeInsets.only(left: 26, right: 8),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: ApLink(
              label: trKey('uiReportsSeeAll', {'name': name}),
              onTap: see,
            ),
          ),
        ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line();

  @override
  Widget build(BuildContext context) => Container(
    height: 1,
    margin: const EdgeInsets.symmetric(horizontal: 16),
    color: context.ap.line,
  );
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.currency,
    required this.name,
    this.detail,
    required this.amount,
    required this.share,
    this.color,
    this.indent = false,
    required this.before,
    required this.than,
    required this.open,
    required this.onTap,
  });

  final String currency, name;

  /// 唯一的子分類，或「其他」裡面有什麼，寫在名稱旁邊。
  final String? detail;
  final num amount, share;
  final Color? color;
  final bool indent;

  /// 比較期是多少。null 是沒有得比。
  final num? before;
  final String than;

  /// 展開了沒有；null 是直接打開交易。
  final bool? open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final stacked = MediaQuery.textScalerOf(context).scale(16) >= 22;
    final before = this.before;
    final small = ApType.sub.copyWith(color: p.text2);
    final title = Text.rich(
      TextSpan(
        text: name,
        style: ApType.row,
        children: [
          if (detail != null) TextSpan(text: '\u3000$detail', style: small),
        ],
      ),
    );
    final note = Wrap(
      spacing: 12,
      alignment: WrapAlignment.spaceBetween,
      children: [
        Text(shareText(share), style: small),
        if (before != null)
          before == 0
              ? Text(trKey('uiReportsNew', {'than': than}), style: small)
              : PlanText(
                  () => deltaText(amount - before, currency),
                  style: small,
                ),
      ],
    );
    final money = ApMoney(amount, currency: currency, style: ApType.amountRow);
    return MergeSemantics(
      child: Semantics(
        button: true,
        expanded: open,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: ApLayout.rowPhone),
            padding: EdgeInsets.fromLTRB(indent ? 38 : 16, 10, 12, 10),
            child: Row(
              children: [
                if (color != null) ...[
                  ApSwatch(color: color!),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (stacked) ...[
                        title,
                        money,
                      ] else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Expanded(child: title),
                            const SizedBox(width: 12),
                            money,
                          ],
                        ),
                      note,
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _Chevron(open: open),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChildRow extends StatelessWidget {
  const _ChildRow({
    required this.currency,
    required this.name,
    required this.amount,
    required this.onTap,
  });

  final String currency, name;
  final num amount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: ApLayout.touch),
          padding: const EdgeInsets.fromLTRB(38, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  children: [
                    Text(name, style: ApType.body),
                    ApMoney(
                      amount,
                      currency: currency,
                      style: ApType.body.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const _Chevron(open: null),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Chevron extends StatelessWidget {
  const _Chevron({required this.open});

  final bool? open;

  @override
  Widget build(BuildContext context) {
    final color = context.ap.text3;
    if (open == null) {
      return Icon(ApIcons.chevronRight, size: 18, color: color);
    }
    return AnimatedRotation(
      turns: open! ? .5 : 0,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : ApTime.expand,
      child: Icon(ApIcons.chevronDown, size: 18, color: color),
    );
  }
}
