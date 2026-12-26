import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'tx_category_picker.dart';
import 'tx_filter.dart';
import 'tx_refs.dart';

/// 選帳戶。空字串是全部。
Future<String?> txPickAccount(
  BuildContext context,
  TxRefs refs,
  String value,
) async {
  final accounts = [
    ...refs.accounts.where((item) => item.isActive),
    ...refs.accounts.where((item) => !item.isActive),
  ];
  final picked = await apPickOption<String>(
    context,
    title: trKey('featuresCommonAccount'),
    value: value,
    options: [
      ApOption(
        '',
        trKey('featuresTransactionsAllAccounts'),
        leading: const ApIconBadge(icon: ApIcons.landmark, small: true),
      ),
      for (final item in accounts)
        ApOption(
          item.id,
          item.name,
          detail: item.isActive ? null : trKey('uiAppTxInactiveAccount'),
          leading: ApIconBadge(icon: txAccountIcon(item.category), small: true),
        ),
    ],
  );
  return picked?.value;
}

/// 「更多」：類型、排序、自訂日期、標籤與計入統計。
Future<TxFilter?> txPickMore(BuildContext context, TxFilter filter) =>
    showModalBottomSheet<TxFilter>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      builder: (_) => _MoreSheet(filter),
    );

class _MoreSheet extends StatefulWidget {
  const _MoreSheet(this.filter);

  final TxFilter filter;

  @override
  State<_MoreSheet> createState() => _MoreSheetState();
}

class _MoreSheetState extends State<_MoreSheet> {
  late String _type = widget.filter.type;
  late bool _statsOnly = widget.filter.statsOnly;
  late DateTime? _from = widget.filter.from;
  late DateTime? _to = widget.filter.to;
  late final Set<String> _tagIds = {...widget.filter.tagIds};
  late bool _everyTag = widget.filter.everyTag;
  late String _sort = widget.filter.sort;
  List<TxnTag>? _tags;
  bool _tagsFailed = false;

  bool get _wrongOrder => _from != null && _to != null && _from!.isAfter(_to!);

  @override
  void initState() {
    super.initState();
    _loadTags();
  }

  Future<void> _loadTags() async {
    setState(() => _tagsFailed = false);
    try {
      final tags = TxnTag.listFrom(await ApiClient.instance.tags());
      if (mounted) setState(() => _tags = tags);
    } catch (_) {
      if (mounted) setState(() => _tagsFailed = true);
    }
  }

  Future<void> _pickDate({required bool start}) async {
    final picked = await apPickDate(
      context,
      initial: (start ? _from ?? _to : _to ?? _from) ?? txToday(),
      today: txToday(),
    );
    if (picked == null || !mounted) return;
    setState(() => start ? _from = picked : _to = picked);
  }

  void _clear() => setState(() {
    _type = 'all';
    _statsOnly = false;
    _from = null;
    _to = null;
    _tagIds.clear();
    _everyTag = false;
    _sort = '';
  });

  void _apply() => Navigator.pop(
    context,
    widget.filter
        .withDates(_from, _to)
        .copyWith(
          type: _type,
          statsOnly: _statsOnly,
          tagIds: _tagIds.toList(),
          everyTag: _everyTag,
          sort: _sort,
        ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final today = txToday();
    final stacked = MediaQuery.textScalerOf(context).scale(16) >= 22;
    final dates = [
      TxDateField(
        label: trKey('mobileLegacyStartDate'),
        date: _from,
        today: today,
        onTap: () => _pickDate(start: true),
        onClear: () => setState(() => _from = null),
      ),
      TxDateField(
        label: trKey('mobileLegacyEndDate'),
        date: _to,
        today: today,
        onTap: () => _pickDate(start: false),
        onClear: () => setState(() => _to = null),
      ),
    ];
    return ApSheet(
      title: trKey('mobileLegacyFilterTransactions'),
      doneLabel: trKey('mobileLegacyApply'),
      onDone: _wrongOrder ? null : _apply,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Heading(trKey('featuresCommonType')),
            ApSegmented<String>(
              options: [
                for (final type in ['all', 'expense', 'income', 'transfer'])
                  (type, txTypeLabel(type)),
              ],
              value: _type,
              onChanged: (type) => setState(() {
                _type = type;
                // 轉帳本來就不計入統計，兩個條件不能同時成立。
                if (type == 'transfer') _statsOnly = false;
              }),
            ),
            const SizedBox(height: 16),
            ApSelect<String>(
              label: trKey('uiTxSortLabel'),
              value: _sort,
              options: [
                for (final sort in txSorts) ApOption(sort, txSortLabel(sort)),
              ],
              onChanged: (sort) => setState(() => _sort = sort),
            ),
            const SizedBox(height: 16),
            _Heading(trKey('uiAppTxCustomDate')),
            if (stacked)
              Column(spacing: 8, children: dates)
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [for (final date in dates) Expanded(child: date)],
              ),
            if (_wrongOrder)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    trKey('uiAppTxDateOrder'),
                    style: ApType.sub.copyWith(color: p.danger),
                  ),
                ),
              ),
            const SizedBox(height: 16),
            _Heading(trKey('uiAppTxTags')),
            if (_tagsFailed)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ApButton.text(
                  label: trKey('uiAppTxTagsFailed'),
                  onPressed: _loadTags,
                ),
              )
            else if (_tags case final tags?)
              tags.isEmpty
                  ? Text(
                      trKey('uiAppTxNoTags'),
                      style: ApType.body.copyWith(color: p.text3),
                    )
                  : Wrap(
                      spacing: 8,
                      children: [
                        for (final tag in tags)
                          if (tag.isActive || _tagIds.contains(tag.id))
                            ApChip(
                              label: tag.name,
                              icon: _tagIds.contains(tag.id)
                                  ? ApIcons.check
                                  : null,
                              selected: _tagIds.contains(tag.id),
                              onTap: () => setState(
                                () => _tagIds.remove(tag.id)
                                    ? null
                                    : _tagIds.add(tag.id),
                              ),
                            ),
                      ],
                    )
            else
              const SizedBox(height: ApLayout.touch),
            // 只選一個時，兩種條件的結果一樣。
            if (_tagIds.length > 1)
              Semantics(
                container: true,
                explicitChildNodes: true,
                label: trKey('uiTxTagModeLabel'),
                child: ApSegmented<bool>(
                  options: [
                    (false, trKey('uiTxTagAny')),
                    (true, trKey('uiTxTagAll')),
                  ],
                  value: _everyTag,
                  onChanged: (every) => setState(() => _everyTag = every),
                ),
              ),
            const SizedBox(height: 8),
            ApSwitchRow(
              title: trKey('uiAppTxStatsOnly'),
              subtitle: trKey('uiAppTxStatsOnlyHint'),
              value: _statsOnly,
              onChanged: (on) => setState(() {
                _statsOnly = on;
                if (on && _type == 'transfer') _type = 'all';
              }),
            ),
            Align(
              child: ApButton.text(
                label: trKey('uiAppTxClearFilters'),
                onPressed: _clear,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String txTypeLabel(String type) => trKey(switch (type) {
  'expense' => 'featuresTransactionsTypeLabelsExpense',
  'income' => 'featuresTransactionsTypeLabelsIncome',
  'transfer' => 'featuresTransactionsTransfer',
  _ => 'mobileLegacyAll',
});

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: ApType.sub.copyWith(
          color: context.ap.text2,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// 一個可以清掉的日期。還沒選時顯示 [label]。
class TxDateField extends StatelessWidget {
  const TxDateField({
    super.key,
    required this.label,
    required this.date,
    required this.today,
    required this.onTap,
    required this.onClear,
  });

  final String label;
  final DateTime? date;
  final DateTime today;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final date = this.date;
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ApCorner.control),
        side: BorderSide(color: p.lineStrong),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: onTap,
                child: Container(
                  constraints: const BoxConstraints(minHeight: ApLayout.touch),
                  alignment: AlignmentDirectional.centerStart,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Text(
                    date == null
                        ? label
                        : ApDateHeader.text(date, today).split('\u3000').first,
                    semanticsLabel: date == null
                        ? null
                        : '$label，${ApDateHeader.text(date, today)}',
                    style: ApType.body.copyWith(
                      color: date == null ? p.text3 : p.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (date != null)
            ApIconButton(
              icon: ApIcons.x,
              label: trKey('mobileLegacyClearDates'),
              onPressed: onClear,
            ),
        ],
      ),
    );
  }
}

/// 篩選用的分類：整個大類、單一分類或未分類，全部是空字串。取消時是 null。
Future<String?> txPickFilterCategory(
  BuildContext context, {
  required TxRefs refs,
  required List<String> kinds,
  required String value,
}) async {
  final picked = await txPickCategory(
    context,
    refs: refs,
    kinds: kinds,
    value: value,
    parents: true,
    extras: [
      ('', trKey('featuresTransactionsAllCategories')),
      (txUncategorized, trKey('dashboardUncategorized')),
    ],
  );
  return picked?.id;
}
