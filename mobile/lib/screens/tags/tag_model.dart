import '../../ledger_clock.dart';
import '../categories/category_model.dart' show autoColor, greyColor;

/// 標籤頁的規則，和網頁的 `components/features/tags/model.ts` 相同。

/// 和伺服器的 NameMaxLength 相同。
const tagNameMax = 30;

class Tag {
  const Tag({
    required this.id,
    required this.name,
    required this.color,
    required this.isActive,
    required this.used,
  });

  factory Tag.fromJson(Map<String, dynamic> json) => Tag(
    id: '${json['id']}',
    name: '${json['name'] ?? ''}',
    color: tagColor(json['color'] as String?),
    isActive: json['isActive'] != false,
    used: json['usageCount'] as num? ?? 0,
  );

  final String id;
  final String name;

  /// 畫面上的顏色，見 [tagColor]。
  final String color;
  final bool isActive;

  /// 幾筆交易貼了它。
  final num used;
}

/// 沒選過顏色的標籤存的是分類的舊預設色，這裡當成灰色。
String tagColor(String? stored) {
  final color = (stored ?? '').toLowerCase();
  return color.isEmpty || color == autoColor ? greyColor : color;
}

/// 存進伺服器的樣子：全形英數變半形，連續空白併成一個。
String tidyTagName(String name) => String.fromCharCodes(
  name.runes.map((c) => c >= 0xFF01 && c <= 0xFF5E ? c - 0xFEE0 : c),
).replaceAll(RegExp(r'\s+'), ' ').trim();

/// 和伺服器一樣，全形半形、大小寫、多餘空白不同也算同名。
String tagNameKey(String name) => tidyTagName(name).toLowerCase();

bool tagNameTaken(List<Tag> tags, {required String id, required String name}) =>
    tags.any((t) => t.id != id && tagNameKey(t.name) == tagNameKey(name));

/// 收支金額與筆數。
class TagTotals {
  const TagTotals(this.expense, this.income, this.count);

  TagTotals.fromJson(Map<dynamic, dynamic> json)
    : this(json['expense'] as num, json['income'] as num, json['count'] as num);

  static const none = TagTotals(0, 0, 0);

  final num expense, income, count;

  num get size => expense > income ? expense : income;

  TagTotals operator +(TagTotals other) => TagTotals(
    expense + other.expense,
    income + other.income,
    count + other.count,
  );
}

/// [id] 是標籤或分類。沒有分類時是 null。
typedef TagLine = ({String? id, TagTotals totals});
typedef TagMonth = ({String month, TagTotals totals, List<TagLine> rows});

class TagStats {
  TagStats(this.perTag, this.combined, this.months);

  factory TagStats.fromJson(Map<String, dynamic> json) => TagStats(
    [
      for (final row in (json['perTag'] as List).cast<Map<dynamic, dynamic>>())
        (id: '${row['tagId']}', totals: TagTotals.fromJson(row)),
    ]..sort((a, b) {
      final bySpent = b.totals.expense.compareTo(a.totals.expense);
      return bySpent != 0
          ? bySpent
          : b.totals.income.compareTo(a.totals.income);
    }),
    TagTotals.fromJson(json['combined'] as Map),
    tagMonths([
      for (final row
          in (json['crossAnalysis'] as List).cast<Map<dynamic, dynamic>>())
        (
          month: '${row['month']}',
          id: row['categoryId'] as String?,
          totals: TagTotals.fromJson(row),
        ),
    ]),
  );

  /// 每個標籤，花得多的在前面。
  final List<TagLine> perTag;

  /// 同一筆交易只算一次的合計。
  final TagTotals combined;
  final List<TagMonth> months;
}

/// 依月份由新到舊，每個月裡金額大的在前面。
List<TagMonth> tagMonths(
  List<({String month, String? id, TagTotals totals})> cross,
) {
  final months = <String, List<TagLine>>{};
  for (final (:month, :id, :totals) in cross) {
    (months[month] ??= []).add((id: id, totals: totals));
  }
  return [
    for (final month in months.keys.toList()..sort((a, b) => b.compareTo(a)))
      (
        month: month,
        totals: months[month]!.fold(
          TagTotals.none,
          (sum, row) => sum + row.totals,
        ),
        rows: months[month]!
          ..sort((a, b) => b.totals.size.compareTo(a.totals.size)),
      ),
  ];
}

enum TagPeriod { year, month, lastMonth, threeMonths, all, custom }

typedef DayRange = ({DateTime? from, DateTime? to});

/// 期間的頭尾兩天。[TagPeriod.custom] 由使用者選，不在這裡。
DayRange periodDays(TagPeriod period, DateTime today) {
  final DateTime(:year, :month) = today;
  return switch (period) {
    TagPeriod.year => (from: DateTime(year), to: DateTime(year, 12, 31)),
    TagPeriod.month => (
      from: DateTime(year, month),
      to: DateTime(year, month + 1, 0),
    ),
    TagPeriod.lastMonth => (
      from: DateTime(year, month - 1),
      to: DateTime(year, month, 0),
    ),
    TagPeriod.threeMonths => (
      from: DateTime(year, month - 2),
      to: DateTime(year, month + 1, 0),
    ),
    TagPeriod.all || TagPeriod.custom => (from: null, to: null),
  };
}

/// 統計的條件，只帶有設定的。只選一個標籤時沒有「全部都有」。
String statsQuery(
  DayRange days, {
  required List<String> ids,
  bool all = false,
}) {
  final query = {
    if (days.from != null) 'dateFrom': LedgerDate.ymd(days.from!),
    if (days.to != null) 'dateTo': LedgerDate.ymd(days.to!),
    if (ids.isNotEmpty) 'tagIds': ids.join(','),
    if (ids.isNotEmpty) 'tagMode': all && ids.length > 1 ? 'all' : 'any',
  };
  return Uri(queryParameters: query).query;
}
