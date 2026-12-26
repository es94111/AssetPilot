import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../ledger_title.dart';
import 'ledger_bound.dart';
import 'tx_filter.dart';
import 'tx_filter_sheets.dart';
import 'tx_month_sheet.dart';
import 'tx_refs.dart';

/// 頁面標題，上面是帳本名稱。唯讀帳本時旁邊寫一個小標。
class TxTitle extends StatelessWidget {
  const TxTitle({super.key, required this.readOnly});

  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final pushed = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    return LedgerTitle(
      // 帶著條件打開的清單，要能跟著換成新帳本的才給換。
      canSwitch:
          !pushed ||
          context.findAncestorWidgetOfExactType<LedgerBound>() != null,
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            header: true,
            namesRoute: true,
            child: Text(
              trKey('uiAppTxTitle'),
              style: pushed ? ApType.section : ApType.title,
            ),
          ),
          if (readOnly)
            Semantics(
              label: trKey('ledgerReadOnlyNotice'),
              excludeSemantics: true,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: p.surface2,
                  borderRadius: BorderRadius.circular(ApCorner.tag),
                ),
                child: Text(
                  trKey('uiAppTxReadOnly'),
                  style: ApType.sub.copyWith(color: p.text2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 頂端的篩選標籤。常用的三個固定在前面，其他條件選了才各自出現一顆。
class TxFilterBar extends StatelessWidget {
  const TxFilterBar({
    super.key,
    required this.filter,
    required this.refs,
    required this.tags,
    required this.onChanged,
  });

  final TxFilter filter;
  final TxRefs refs;

  /// 選過的標籤名稱。
  final Map<String, String> tags;
  final ValueChanged<TxFilter> onChanged;

  Future<void> _apply(Future<TxFilter?> picked) async {
    final next = await picked;
    if (next != null) onChanged(next);
  }

  Future<TxFilter?> _account(BuildContext context) async {
    final id = await txPickAccount(context, refs, filter.accountId);
    return id == null ? null : filter.copyWith(accountId: id);
  }

  Future<TxFilter?> _category(BuildContext context) async {
    final current = refs.category(filter.categoryId)?.type;
    final kinds = switch (filter.type) {
      'income' => ['income'],
      'expense' => ['expense'],
      _ when current == 'income' => ['income', 'expense'],
      _ => ['expense', 'income'],
    };
    final picked = await txPickFilterCategory(
      context,
      refs: refs,
      kinds: kinds,
      value: filter.categoryId,
    );
    return picked == null ? null : filter.copyWith(categoryId: picked);
  }

  /// 「家用 或 旅行」「家用 和 旅行」。名稱還沒讀到時寫有幾個。
  String _tagLabel() {
    final ids = filter.tagIds, names = [for (final id in ids) ?tags[id]];
    return names.length == ids.length
        ? names.join(
            trKey(filter.everyTag ? 'uiTxTagJoinAll' : 'uiTxTagJoinAny'),
          )
        : trKey('uiTxTagCount', {'count': ids.length});
  }

  @override
  Widget build(BuildContext context) {
    final account = filter.accountId;
    final category = filter.categoryId;
    final date = filter.chipLabel(txToday());
    final chips = [
      // 排在最前面，不用往左滑就看得到順序換過了。
      if (filter.sort.isNotEmpty)
        ApChip(
          label: txSortLabel(filter.sort),
          icon: ApIcons.arrowUpDown,
          selected: true,
          onTap: () => _apply(txPickMore(context, filter)),
          onRemove: () => onChanged(filter.copyWith(sort: '')),
        ),
      ApChip(
        label: date ?? trKey('uiAppTxAllTime'),
        selected: date != null,
        dropdown: true,
        onTap: () => _apply(txPickMonth(context, filter)),
        onRemove: () => onChanged(filter.withDates(null, null)),
      ),
      ApChip(
        label: account.isEmpty
            ? trKey('featuresCommonAccount')
            : refs.accountName(account).ifEmpty(trKey('featuresCommonAccount')),
        selected: account.isNotEmpty,
        dropdown: true,
        onTap: () => _apply(_account(context)),
        onRemove: () => onChanged(filter.copyWith(accountId: '')),
      ),
      ApChip(
        label: switch (category) {
          '' => trKey('dashboardTableCategory'),
          txUncategorized => trKey('dashboardUncategorized'),
          _ => refs.category(category)?.name ?? trKey('dashboardTableCategory'),
        },
        selected: category.isNotEmpty,
        dropdown: true,
        onTap: () => _apply(_category(context)),
        onRemove: () => onChanged(filter.copyWith(categoryId: '')),
      ),
      ApChip(
        // 選了的條件排在後面，可能要往左滑才看得到，所以寫上有幾個。
        label: filter.moreCount == 0
            ? trKey('mobileLegacyMore')
            : trKey('uiAppTxMoreN', {'count': filter.moreCount}),
        icon: ApIcons.slidersHorizontal,
        selected: filter.moreCount > 0,
        onTap: () => _apply(txPickMore(context, filter)),
      ),
      if (filter.type != 'all')
        ApChip(
          label: txTypeLabel(filter.type),
          selected: true,
          onTap: () => _apply(txPickMore(context, filter)),
          onRemove: () => onChanged(filter.copyWith(type: 'all')),
        ),
      if (filter.tagIds.isNotEmpty)
        ConstrainedBox(
          // 選了很多標籤時換行，不會長到找不到 ✕。
          constraints: const BoxConstraints(maxWidth: 328),
          child: ApChip(
            label: _tagLabel(),
            icon: ApIcons.tag,
            selected: true,
            onTap: () => _apply(txPickMore(context, filter)),
            onRemove: () => onChanged(filter.copyWith(tagIds: const [])),
          ),
        ),
      if (filter.statsOnly)
        ApChip(
          label: trKey('uiAppTxCounted'),
          selected: true,
          onTap: () => _apply(txPickMore(context, filter)),
          onRemove: () => onChanged(filter.copyWith(statsOnly: false)),
        ),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(spacing: 8, children: chips),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// 篩選下面的一行：左邊共幾筆，右邊「匯出」「選取」和「行事曆」。
class TxListBar extends StatelessWidget {
  const TxListBar({
    super.key,
    this.count,
    this.export,
    this.canSelect = false,
    this.onSelect,
    this.onCalendar,
  });

  /// 全部符合條件的筆數。還沒讀到或一筆都沒有時不寫。
  final int? count;

  /// 匯出的按鈕。
  final Widget? export;

  /// 檢視者不能改，沒有「選取」。
  final bool canSelect;

  /// 正在多選時是 null：按鈕留在原位但不能按，清單才不會跳動。
  final VoidCallback? onSelect;

  /// 帶著條件打開的清單沒有這個入口。
  final VoidCallback? onCalendar;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: ApLayout.touch),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            (count ?? 0) == 0
                ? ''
                : trKey('uiAppTxCount', {'count': formatMoney(count!)}),
            style: ApType.body.copyWith(color: context.ap.text2),
          ),
          // 字級很大時放不進同一行。
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              ?export,
              if (canSelect)
                ApButton.text(label: trKey('uiTxSelect'), onPressed: onSelect),
              if (onCalendar != null)
                ApButton.text(
                  label: trKey('featuresCalendarTitle'),
                  icon: ApIcons.calendarDays,
                  onPressed: onCalendar,
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// 全部結果的支出、收入、結餘，不是只算目前載入的。
class TxTotals extends StatelessWidget {
  const TxTotals(this.summary, {super.key, this.type = 'all'});

  final TxnSummary summary;

  /// 只看支出或只看收入時，另外兩格沒有意義，不顯示。
  final String type;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final stacked = MediaQuery.textScalerOf(context).scale(16) >= 22;
    final label = ApType.sub.copyWith(color: p.text2);
    const style = ApType.amountRow;
    final cells = [
      if (type != 'income')
        (
          trKey('featuresTransactionsTypeLabelsExpense'),
          ApMoney(-summary.expense, style: style, color: p.text, fit: true),
        ),
      if (type != 'expense')
        (
          trKey('featuresTransactionsTypeLabelsIncome'),
          ApMoney(
            summary.income,
            sign: ApSign.always,
            style: style,
            color: p.income,
            fit: true,
          ),
        ),
      if (type == 'all')
        (
          trKey('uiAppTxNet'),
          ApMoney(
            summary.net,
            sign: ApSign.always,
            style: style,
            color: p.text,
            fit: true,
          ),
        ),
    ];
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: stacked
            ? Column(
                children: [
                  for (final (name, amount) in cells)
                    MergeSemantics(
                      child: Row(
                        spacing: 12,
                        children: [
                          Text(name, style: label),
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: amount,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  for (final (name, amount) in cells)
                    Flexible(
                      child: MergeSemantics(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, style: label),
                            amount,
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

/// 搜尋框，停 300 毫秒才查。
class TxSearchBox extends StatefulWidget {
  const TxSearchBox({
    super.key,
    required this.controller,
    required this.onSearch,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSearch;

  @override
  State<TxSearchBox> createState() => _TxSearchBoxState();
}

class _TxSearchBoxState extends State<TxSearchBox> {
  /// 注音還沒選字之前不要查，否則每按一個音就跳一次。
  static final _zhuyin = RegExp('[\u3100-\u312F\u31A0-\u31BFˊˇˋ˙]');

  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _changed(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      final TextEditingValue(:text, :composing) = widget.controller.value;
      if (composing.isValid && _zhuyin.hasMatch(composing.textInside(text))) {
        return;
      }
      widget.onSearch(text.trim());
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: ApSearchField(
      // 字級很大時長的提示會折行，把輸入框撐高。
      label: trKey(
        MediaQuery.textScalerOf(context).scale(16) >= 24
            ? 'uiAppTxSearch'
            : 'uiAppTxSearchHint',
      ),
      controller: widget.controller,
      autofocus: true,
      onChanged: _changed,
    ),
  );
}
