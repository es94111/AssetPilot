import 'package:material_ui/material_ui.dart';

import '../../format.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanFailed;
import '../settings/settings_parts.dart';
import '../transactions/tx_filter_sheets.dart' show TxDateField;
import 'tag_model.dart';
import 'tag_stats_source.dart';

/// 標籤很多時先放最常用的。
const _first = 8;

/// 一段期間裡，每個標籤花了多少、收了多少。改條件就會自己更新。
class TagStatsCard extends StatelessWidget {
  const TagStatsCard({super.key, required this.source, required this.tags});

  final TagStatsSource source;
  final List<Tag> tags;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: source,
    builder: (context, _) => ApCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Heading(trKey('uiTagsStatsTitle'), style: ApType.section),
          const SizedBox(height: 12),
          ..._conditions(context),
          const SizedBox(height: 20),
          _results(context),
        ],
      ),
    ),
  );

  // ── 條件 ───────────────────────────────────────────────────

  List<Widget> _conditions(BuildContext context) {
    final used = [
      for (final tag in tags)
        if (tag.used > 0) tag,
    ]..sort((a, b) => b.used.compareTo(a.used));
    final ids = source.ids;
    final choices = source.allChoices || used.length <= _first + 2
        ? used
        : [
            for (final (index, tag) in used.indexed)
              if (index < _first || ids.contains(tag.id)) tag,
          ];
    return [
      ApSelect<TagPeriod>(
        label: trKey('uiTagsStatsPeriod'),
        value: source.period,
        options: [
          ApOption(TagPeriod.year, trKey('uiTagsStatsYear')),
          ApOption(TagPeriod.month, trKey('uiTagsStatsMonth')),
          ApOption(TagPeriod.lastMonth, trKey('uiTagsStatsLastMonth')),
          ApOption(TagPeriod.threeMonths, trKey('uiTagsStatsThreeMonths')),
          ApOption(TagPeriod.all, trKey('uiTagsStatsAll')),
          ApOption(TagPeriod.custom, trKey('uiTagsStatsCustom')),
        ],
        onChanged: (value) => source.change(() => source.period = value),
      ),
      if (source.period == TagPeriod.custom) ...[
        const SizedBox(height: 12),
        _dates(context),
      ],
      if (used.length > 1) ...[
        const SizedBox(height: 16),
        _Heading(trKey('uiTagsStatsPick'), style: _label(context)),
        Wrap(
          spacing: 8,
          children: [
            for (final tag in choices)
              ApChip(
                label: tag.name,
                icon: ids.contains(tag.id) ? ApIcons.check : null,
                selected: ids.contains(tag.id),
                onTap: () => source.change(() {
                  if (!source.picked.remove(tag.id)) source.picked.add(tag.id);
                }),
              ),
            if (choices.length < used.length)
              ApButton.text(
                label: trKey('uiTagsStatsMore', {'count': used.length}),
                onPressed: () => source.change(() => source.allChoices = true),
              ),
          ],
        ),
      ],
      if (ids.length > 1) ...[
        const SizedBox(height: 12),
        Semantics(
          container: true,
          label: trKey('uiTagsStatsMode'),
          child: ApSegmented<bool>(
            options: [
              (false, trKey('uiTagsStatsAny')),
              (true, trKey('uiTagsStatsAllOf')),
            ],
            value: source.every,
            onChanged: (every) => source.change(() => source.every = every),
          ),
        ),
      ],
    ];
  }

  Widget _dates(BuildContext context) {
    final today = LedgerClock.today();
    final (:from, :to) = source.custom;
    Future<void> pick({required bool start}) async {
      final day = await apPickDate(
        context,
        initial: (start ? from ?? to : to ?? from) ?? today,
        today: today,
      );
      if (day == null) return;
      // 選的時候另一邊可能也改了，看現在的。
      final now = source.custom;
      source.change(
        () => source.custom = start
            ? (from: day, to: now.to)
            : (from: now.from, to: day),
      );
    }

    final fields = [
      TxDateField(
        label: trKey('uiTagsStatsFrom'),
        date: from,
        today: today,
        onTap: () => pick(start: true),
        onClear: () =>
            source.change(() => source.custom = (from: null, to: to)),
      ),
      TxDateField(
        label: trKey('uiTagsStatsTo'),
        date: to,
        today: today,
        onTap: () => pick(start: false),
        onClear: () =>
            source.change(() => source.custom = (from: from, to: null)),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (bigText(context))
          Column(spacing: 8, children: fields)
        else
          Row(
            spacing: 12,
            children: [for (final field in fields) Expanded(child: field)],
          ),
        if (source.reversed)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(
              liveRegion: true,
              child: Text(
                trKey('uiTagsStatsBadRange'),
                style: ApType.sub.copyWith(color: context.ap.danger),
              ),
            ),
          ),
      ],
    );
  }

  // ── 結果 ───────────────────────────────────────────────────

  Widget _results(BuildContext context) {
    final stats = source.data;
    if (stats == null) {
      return source.error == null
          ? ApSkeleton.rows()
          : PlanFailed(error: source.error, onRetry: source.load);
    }
    if (source.outdated && source.error == null) {
      // 還是上一個條件的內容，淡一點，也不讓報讀軟體當成新的唸出來。
      return ExcludeSemantics(
        child: Opacity(opacity: .5, child: _numbers(context, stats)),
      );
    }
    return _numbers(context, stats);
  }

  Widget _numbers(BuildContext context, TagStats stats) {
    final names = {for (final tag in tags) tag.id: tag};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (source.error != null) ...[
          SettingNotice(
            trKey('uiTagsStatsFailed'),
            live: true,
            action: ApButton.outline(
              label: trKey('uiAppRetry'),
              onPressed: source.loading ? null : source.load,
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (stats.combined.count == 0)
          ApEmptyState(title: trKey('uiTagsStatsNone'))
        else ...[
          _Heading(trKey('uiTagsStatsTotal'), style: _label(context)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 24,
            runSpacing: 8,
            children: [
              _Fact(
                trKey('featuresCommonExpense'),
                ApMoney(stats.combined.expense),
              ),
              _Fact(
                trKey('featuresCommonIncome'),
                ApMoney.flow(stats.combined.income, ApFlow.income),
              ),
              _Fact(
                trKey('featuresTagsStatsCount'),
                Text(_count(stats.combined)),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _Heading(trKey('uiTagsStatsPerTag')),
          for (final (index, row) in stats.perTag.indexed)
            _line(
              context,
              row.totals,
              first: index == 0,
              title: names[row.id]?.name ?? '—',
              badge: ApCategoryBadge(
                name: '',
                color: tagColor(names[row.id]?.color),
                small: true,
              ),
            ),
          const SizedBox(height: 24),
          _Heading(trKey('uiTagsStatsByMonth')),
          for (final month in stats.months) ...[
            const SizedBox(height: 8),
            _month(context, month),
          ],
          const SizedBox(height: 16),
          Text(
            trKey('uiTagsStatsNote'),
            style: ApType.sub.copyWith(color: context.ap.text2),
          ),
        ],
      ],
    );
  }

  Widget _month(BuildContext context, TagMonth month) {
    final [year, number] = month.month.split('-');
    return ApDisclosure(
      title: trKey('uiTagsStatsMonthTitle', {
        'year': year,
        'month': int.parse(number),
      }),
      hint: _money(month.totals, style: ApType.body),
      open: source.openMonths.contains(month.month),
      onChanged: (open) => source.change(
        () => open
            ? source.openMonths.add(month.month)
            : source.openMonths.remove(month.month),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Column(
          children: [
            for (final (index, row) in month.rows.indexed)
              _category(context, row, first: index == 0),
          ],
        ),
      ),
    );
  }

  Widget _category(BuildContext context, TagLine row, {required bool first}) {
    final category = source.categories[row.id];
    return _line(
      context,
      row.totals,
      first: first,
      // 分類的名稱沒讀到時不能說成「沒有分類」。
      title:
          category?.name ??
          (row.id == null ? trKey('uiHomeUncategorized') : '—'),
      badge: ApCategoryBadge(
        name: category?.name ?? '',
        parent: source.categories[category?.parentId]?.name ?? '',
        color: category?.color ?? '',
        kind: category?.type ?? 'expense',
        small: true,
      ),
    );
  }

  Widget _line(
    BuildContext context,
    TagTotals totals, {
    required bool first,
    required String title,
    required Widget badge,
  }) => Column(
    children: [
      if (!first) Divider(height: 1, indent: 44, color: context.ap.line),
      ApRow(
        padding: EdgeInsets.zero,
        leading: badge,
        title: title,
        subtitle: _count(totals),
        amount: _money(totals),
        // 兩種都有時主要寫支出，收入寫在下面。
        note: totals.expense != 0 && totals.income != 0
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(trKey('uiTagsStatsIncomeToo')),
                  const SizedBox(width: 4),
                  ApMoney.flow(totals.income, ApFlow.income, style: ApType.sub),
                ],
              )
            : null,
      ),
    ],
  );

  Widget _money(TagTotals totals, {TextStyle? style}) =>
      totals.expense != 0 || totals.income == 0
      ? ApMoney(totals.expense, style: style)
      : ApMoney.flow(
          totals.income,
          ApFlow.income,
          style: style ?? ApType.amountRow,
        );

  String _count(TagTotals totals) =>
      trKey('uiTagsCount', {'count': intFmt(totals.count)});

  TextStyle _label(BuildContext context) => ApType.body.copyWith(
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w500,
    color: context.ap.text2,
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {this.style = ApType.row});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(text, style: style.copyWith(fontWeight: FontWeight.w600)),
  );
}

/// 上面小字是名稱，下面是數字。
class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);

  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 88),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: ApType.sub.copyWith(color: context.ap.text2)),
          DefaultTextStyle.merge(style: ApType.amountRow, child: value),
        ],
      ),
    ),
  );
}
