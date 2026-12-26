import 'package:material_ui/material_ui.dart';

import '../../api/transactions_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';

/// 分類篩選的「未分類」，和伺服器約定的值。
const txUncategorized = '__uncategorized__';

/// 排序的選項與順序，和網頁的 `SORTS` 相同。空字串是日期由新到舊。
const txSorts = ['', 'date_asc', 'amount_desc', 'amount_asc'];

String txSortLabel(String sort) => switch (sort) {
  'date_asc' => trKey('uiTxSortDate_asc'),
  'amount_desc' => trKey('uiTxSortAmount_desc'),
  'amount_asc' => trKey('uiTxSortAmount_asc'),
  _ => trKey('uiTxSortDate_desc'),
};

/// `12/24`，不是今年時加上年份。
String txShortDate(DateTime day, DateTime today) => day.year == today.year
    ? '${day.month}/${day.day}'
    : '${day.year}/${day.month}/${day.day}';

String txYmd(DateTime day) =>
    '${day.year}-${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// 帳本時區的今天。測試與畫圖時可以固定。
DateTime txToday() => DateUtils.dateOnly(txTodayOverride ?? LedgerClock.now());

@visibleForTesting
DateTime? txTodayOverride;

/// 交易清單的條件。改條件一律產生新的一份。
@immutable
class TxFilter {
  const TxFilter({
    this.from,
    this.to,
    this.type = 'all',
    this.accountId = '',
    this.categoryId = '',
    this.tagIds = const [],
    this.everyTag = false,
    this.statsOnly = false,
    this.keyword = '',
    this.reportShare = false,
    this.exact = false,
    this.sort = '',
  });

  factory TxFilter.month(DateTime month) => TxFilter(
    from: DateTime(month.year, month.month),
    to: DateTime(month.year, month.month + 1, 0),
  );

  final DateTime? from;
  final DateTime? to;

  /// all、expense、income、transfer。
  final String type;
  final String accountId;
  final String categoryId;
  final List<String> tagIds;

  /// 選了好幾個標籤時，要每個都有。false 是有其中一個就算。
  final bool everyTag;

  /// 只看計入統計的交易。
  final bool statsOnly;
  final String keyword;

  /// 從分類報表點進來時，金額用發票品項拆分後的份額。
  final bool reportShare;

  /// 只看直接記在 [categoryId] 的，不包含子分類。
  final bool exact;

  /// [txSorts] 其中一個。只換順序，不算條件。
  final String sort;

  TxFilter copyWith({
    String? type,
    String? accountId,
    String? categoryId,
    List<String>? tagIds,
    bool? everyTag,
    bool? statsOnly,
    String? keyword,
    String? sort,
  }) => TxFilter(
    from: from,
    to: to,
    type: type ?? this.type,
    accountId: accountId ?? this.accountId,
    categoryId: categoryId ?? this.categoryId,
    tagIds: tagIds ?? this.tagIds,
    everyTag: (everyTag ?? this.everyTag) && (tagIds ?? this.tagIds).isNotEmpty,
    statsOnly: statsOnly ?? this.statsOnly,
    keyword: keyword ?? this.keyword,
    reportShare: reportShare,
    exact: exact && (categoryId == null || categoryId == this.categoryId),
    sort: sort ?? this.sort,
  );

  TxFilter withDates(DateTime? from, DateTime? to) => TxFilter(
    from: from,
    to: to,
    type: type,
    accountId: accountId,
    categoryId: categoryId,
    tagIds: tagIds,
    everyTag: everyTag,
    statsOnly: statsOnly,
    keyword: keyword,
    reportShare: reportShare,
    exact: exact,
    sort: sort,
  );

  /// 依金額排序時不分日期。
  bool get byDay => sort.isEmpty || sort == 'date_asc';

  bool get hasDates => from != null || to != null;

  /// 收在「更多」裡的條件有幾個。自訂日期顯示在月份那顆，不算在這裡。
  int get moreCount =>
      [type != 'all', statsOnly, tagIds.isNotEmpty].where((on) => on).length;

  /// 除了日期，還有沒有別的條件。
  bool get narrowed =>
      moreCount > 0 ||
      accountId.isNotEmpty ||
      categoryId.isNotEmpty ||
      keyword.isNotEmpty;

  /// 日期剛好是一整個月時，回傳那個月。
  DateTime? get month {
    final from = this.from, to = this.to;
    if (from == null || to == null || from.day != 1) return null;
    final last = DateTime(from.year, from.month + 1, 0);
    return DateUtils.isSameDay(last, to) ? from : null;
  }

  /// 篩選那顆標籤上的字：「本月 12/1–12/31」，常用的期間說出名稱，和網頁相同。
  String? chipLabel(DateTime today) {
    final month = this.month;
    if (month == null) return dateLabel(today);
    final ago = (today.year - month.year) * 12 + today.month - month.month;
    final name = switch (ago) {
      0 => trKey('uiTxPresetMonth'),
      1 => trKey('uiTxPresetLastMonth'),
      _ => dateLabel(today)!,
    };
    final year = month.year == today.year ? '' : '${month.year}/';
    return ago > 1 && year.isNotEmpty
        ? name
        : '$name $year${month.month}/1–$year${to!.month}/${to!.day}';
  }

  /// 句子裡的期間，例如「12 月」「12/1–12/24」。沒有限制日期時是 null。
  String? dateLabel(DateTime today) {
    final from = this.from, to = this.to;
    if (from == null && to == null) return null;
    if (month case final month?) {
      return month.year == today.year
          ? trKey('uiAppTxMonth', {'month': month.month})
          : trKey('uiAppTxYearMonth', {
              'year': month.year,
              'month': month.month,
            });
    }
    String day(DateTime d) => txShortDate(d, today);
    if (from == null) return trKey('uiAppTxUntil', {'date': day(to!)});
    if (to == null) return trKey('uiAppTxSince', {'date': day(from)});
    if (DateUtils.isSameDay(from, to)) return day(from);
    final wholeYear =
        from.month == 1 && from.day == 1 && to.month == 12 && to.day == 31;
    if (wholeYear && from.year == to.year) {
      return trKey('uiAppTxYear', {'year': from.year});
    }
    return '${day(from)}–${day(to)}';
  }

  /// 送給伺服器的條件，參數名稱和網頁的網址相同。
  Map<String, String> get query {
    final keyword = this.keyword.trim();
    return {
      'sort': sort.isEmpty ? 'date_desc' : sort,
      if (type != 'all') 'type': type,
      if (from case final from?) 'dateFrom': txYmd(from),
      if (to case final to?) 'dateTo': txYmd(to),
      if (accountId.isNotEmpty) 'accountId': accountId,
      if (categoryId.isNotEmpty) ...{
        'categoryId': categoryId,
        if (exact) 'categoryMatch': 'exact',
      },
      if (reportShare) 'categorySource': 'report',
      if (keyword.isNotEmpty) 'keyword': keyword,
      if (statsOnly) 'includedInStats': '1',
      if (tagIds.isNotEmpty) 'tagIds': tagIds.join(','),
      if (everyTag && tagIds.isNotEmpty) 'tagMode': 'all',
    };
  }

  /// 清單的一頁，一筆轉帳只列一次。
  Future<TransactionPage> fetch({required int page, required int pageSize}) =>
      ApiClient.instance.transactionPage(
        {
          ...query,
          'summary': '1',
          'mergeTransfers': '1',
          'includeLinkedInvoice': '1',
        },
        page: page,
        limit: pageSize,
      );
}
