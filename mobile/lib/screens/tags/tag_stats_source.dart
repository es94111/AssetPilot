import '../../api/tags_api.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../plan/plan_source.dart';
import 'tag_model.dart';

/// 統計與它的條件。放在頁面裡，捲出畫面再回來時選好的都還在。
class TagStatsSource extends PlanSource<TagStats> {
  TagPeriod period = TagPeriod.year;

  /// 自己選的日期，可以只有一邊。
  DayRange custom = (from: null, to: null);
  final picked = <String>{};

  /// 選了好幾個標籤時，要全部都有才算。
  bool every = false;

  /// 標籤很多時，有沒有全部列出來。
  bool allChoices = false;

  /// 展開的月份。
  final openMonths = <String>{};

  /// 現在的標籤。別處刪掉的不能留在條件裡，畫面上會看不到是哪一個。
  List<Tag> _tags = const [];
  Map<String, Category> categories = const {};

  bool get _used => _tags.any((tag) => tag.used > 0);

  /// 每一份內容是用哪個條件讀的。
  final _queries = Expando<String>();

  /// 畫面上的內容屬於哪個條件。
  String? get _shown => data == null ? null : _queries[data!];

  /// 最近一次是用哪個條件去讀的，可能還沒讀到。
  String? _asked;

  DayRange get days => period == TagPeriod.custom
      ? custom
      : periodDays(period, LedgerClock.today());

  bool get reversed => switch (days) {
    (:final from?, :final to?) => from.isAfter(to),
    _ => false,
  };

  List<String> get ids => [
    for (final tag in _tags)
      if (tag.used > 0 && picked.contains(tag.id)) tag.id,
  ];

  String get _query => statsQuery(days, ids: ids, all: every);

  /// 條件改了，新的內容還沒讀到。
  bool get outdated => _shown != null && _shown != _query;

  /// 標籤清單更新了。都還沒用過就不用讀。
  void follow(List<Tag> tags) {
    _tags = tags;
    if (!_used) return;
    start();
    if (_asked != null && _asked != _query) load();
  }

  /// 改條件，馬上重讀。
  void change(void Function() update) {
    update();
    changed();
    // 和正在讀的比，不和畫面上的比：很快改了又改回來時，讀到的才是現在這個條件的。
    if (_asked != _query) load();
  }

  @override
  Future<void> load() async {
    if (_used && !reversed) await super.load();
  }

  @override
  Future<TagStats> fetch() async {
    final query = _asked = _query;
    final (stats, rows) = await (
      api.tagStats(query),
      // 分類讀不到時照樣有金額，名稱先沿用上次的。
      api.categories().then<List<dynamic>?>((r) => r, onError: (_) => null),
    ).wait;
    final parsed = TagStats.fromJson(stats);
    _queries[parsed] = query;
    if (query == _query && rows != null) {
      categories = {
        for (final row in rows)
          '${row['id']}': Category.fromJson(
            (row as Map).cast<String, dynamic>(),
          ),
      };
    }
    return parsed;
  }
}
