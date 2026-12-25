import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../account_order.dart';
import '../../ledger_clock.dart';
import '../../models.dart';

/// 這位使用者平常怎麼記帳：每個分類常在什麼時間用、上次用哪個帳戶。
///
/// 從近 90 天的交易整理出來，只留分類與帳戶的識別碼和次數，沒有金額與備註，
/// 存在手機上。開啟記一筆時先用上次整理好的，新的留到下次，位置才不會跳動。
class AddHabits {
  const AddHabits({
    this.samples = const {},
    this.uses = const {},
    this.lastAccountId,
    this.pinned = const {},
    this.pinnedMonth = '',
    this.accountUses = const {},
  });

  /// 少於這個筆數就用預設的分類。
  static const enough = 20;
  static const days = 90;
  static const _prefix = 'assetpilot.addHabits.v1.';

  /// 支出、收入各有幾筆。
  final Map<String, int> samples;
  final Map<String, CategoryUse> uses;

  /// 最近一次用的帳戶。
  final String? lastAccountId;

  /// 第二排固定的分類，一個月最多換一次。
  final Map<String, List<String>> pinned;
  final String pinnedMonth;

  /// 每個帳戶最近 30 天用了幾次，選帳戶時常用的排前面。
  final Map<String, int> accountUses;

  String? accountOf(String? categoryId) => uses[categoryId]?.accountId;

  bool knows(String type) => (samples[type] ?? 0) >= enough;

  /// 整理交易。[previous] 的固定分類在同一個月內沿用。
  factory AddHabits.from(
    List<Txn> rows, {
    required DateTime today,
    AddHabits? previous,
  }) {
    final samples = <String, int>{};
    final uses = <String, CategoryUse>{};
    final latest = <String, String>{};
    String? lastAccount;
    var lastSeen = '';
    for (final row in rows) {
      final date = DateTime.tryParse(row.date);
      if (date == null || date.isAfter(today) || row.isFxFee) continue;
      if (row.type != 'expense' && row.type != 'income') continue;
      // 固定收支是系統記的，不代表使用者的習慣。
      if (row.fromRecurring || row.categoryId.isEmpty) continue;
      samples[row.type] = (samples[row.type] ?? 0) + 1;
      final created = row.createdAt == null
          ? null
          : LedgerClock.at(row.createdAt!);
      final seen = '${row.date} ${row.createdAt?.millisecondsSinceEpoch ?? 0}';
      final use = uses[row.categoryId] ??= CategoryUse();
      // 最近 30 天的習慣比較重要。
      final weight = today.difference(date).inDays <= 30 ? 2 : 1;
      use.total += weight;
      // 事後補記的帳，建立時間不是消費時間。
      if (created != null && LedgerDate.ymd(created) == row.date) {
        final slot = (created.hour * 60 + created.minute) ~/ 30;
        use.slots[slot] = (use.slots[slot] ?? 0) + weight;
      }
      if (row.accountId.isEmpty) continue;
      if (seen.compareTo(latest[row.categoryId] ?? '') > 0) {
        latest[row.categoryId] = seen;
        use.accountId = row.accountId;
      }
      if (seen.compareTo(lastSeen) > 0) {
        lastSeen = seen;
        lastAccount = row.accountId;
      }
    }
    final month = LedgerDate.ymd(today).substring(0, 7);
    final types = {for (final row in rows) row.categoryId: row.type};
    final pinned = <String, List<String>>{};
    for (final type in ['expense', 'income']) {
      final kept = previous?.pinnedMonth == month
          ? previous?.pinned[type]
          : null;
      if (kept != null && kept.isNotEmpty) {
        pinned[type] = kept;
      } else if ((samples[type] ?? 0) >= enough) {
        final ids = uses.keys.where((id) => types[id] == type).toList()
          ..sort((a, b) => _order(uses[b]!.total, uses[a]!.total, a, b));
        pinned[type] = ids.take(5).toList();
      }
    }
    return AddHabits(
      samples: samples,
      uses: uses,
      lastAccountId: lastAccount,
      pinned: pinned,
      pinnedMonth: month,
      accountUses: countAccountUses(rows, today),
    );
  }

  static int _order(int a, int b, String idA, String idB) =>
      a != b ? a.compareTo(b) : idA.compareTo(idB);

  /// 記一筆要排出的兩排分類。第一排跟著時間變，第二排固定；兩排不重複。
  AddArrangement arrange(
    String type,
    List<Category> categories,
    DateTime time,
  ) {
    final available = [
      for (final category in categories)
        if (category.type == type && !category.isParent) category,
    ];
    final ids = {for (final category in available) category.id};
    final fallback = _defaults(type, available);
    if (!knows(type)) {
      return AddArrangement(
        fallback.take(5).toList(),
        fallback.skip(5).take(5).toList(),
        fallback.take(10).toList(),
        false,
      );
    }
    final fixed = <String>{...?pinned[type]?.where(ids.contains)}.take(5);
    final minute = time.hour * 60 + time.minute;
    int score(String id) => uses[id]?.around(minute) ?? 0;
    int total(String id) => uses[id]?.total ?? 0;
    final rest = [
      for (final id in fallback)
        if (!fixed.contains(id)) id,
    ];
    final position = {for (final (index, id) in rest.indexed) id: index};
    rest.sort((a, b) {
      final byTime = score(b).compareTo(score(a));
      if (byTime != 0) return byTime;
      final byTotal = total(b).compareTo(total(a));
      return byTotal != 0 ? byTotal : position[a]!.compareTo(position[b]!);
    });
    final first = rest.take(5).toList();
    final second = [...fixed, ...rest.skip(5)].take(5).toList();
    final ten = [...first, ...second];
    final place = {for (final (index, id) in ten.indexed) id: index};
    return AddArrangement(
      first,
      second,
      ten..sort((a, b) {
        final byTime = score(b).compareTo(score(a));
        return byTime != 0 ? byTime : place[a]!.compareTo(place[b]!);
      }),
    );
  }

  static const _common = [
    '早餐',
    '午餐',
    '晚餐',
    '飲料',
    '咖啡',
    '點心',
    '捷運',
    '大眾運輸',
    '公車',
    '日用品',
    '超市',
    '食材',
    '停車',
    '加油',
  ];

  /// 還沒有足夠紀錄時的順序：先放大家常用的，再照分類清單的順序。
  static List<String> _defaults(String type, List<Category> available) {
    if (type != 'expense') return [for (final c in available) c.id];
    int rank(Category category) {
      final index = _common.indexWhere(category.name.contains);
      return index < 0 ? _common.length : index;
    }

    final order = {for (final (index, c) in available.indexed) c.id: index};
    return ([...available]..sort((a, b) {
          final byName = rank(a).compareTo(rank(b));
          return byName != 0 ? byName : order[a.id]!.compareTo(order[b.id]!);
        }))
        .map((c) => c.id)
        .toList();
  }

  /// [place] 是使用者與帳本，每本帳各記一份。
  static Future<AddHabits?> load(String place) async {
    try {
      final preferences = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 1),
      );
      final text = preferences.getString('$_prefix$place');
      return text == null
          ? null
          : AddHabits._fromJson(jsonDecode(text) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String place) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString('$_prefix$place', jsonEncode(_toJson()));
    } catch (_) {
      // 記不住時下次再整理一次就好。
    }
  }

  factory AddHabits._fromJson(Map<String, dynamic> json) => AddHabits(
    samples: (json['samples'] as Map).cast<String, int>(),
    uses: {
      for (final entry in (json['uses'] as Map<String, dynamic>).entries)
        entry.key: CategoryUse.fromJson(entry.value as Map<String, dynamic>),
    },
    lastAccountId: json['account'] as String?,
    pinned: {
      for (final entry in (json['pinned'] as Map<String, dynamic>).entries)
        entry.key: (entry.value as List).cast<String>(),
    },
    pinnedMonth: json['month'] as String,
    // 舊版存的沒有這一項，讀到新的紀錄就會補上。
    accountUses: (json['accounts'] as Map? ?? const {}).cast<String, int>(),
  );

  Map<String, dynamic> _toJson() => {
    'samples': samples,
    'uses': {for (final e in uses.entries) e.key: e.value.toJson()},
    'account': lastAccountId,
    'pinned': pinned,
    'month': pinnedMonth,
    'accounts': accountUses,
  };
}

/// 排好的十個分類。
class AddArrangement {
  const AddArrangement([
    this.now = const [],
    this.fixed = const [],
    this.likely = const [],
    this.personal = true,
  ]);

  /// 第一排：這個時間常用，不含第二排的。
  final List<String> now;

  /// 第二排：最常用的，位置固定。
  final List<String> fixed;

  /// 矮螢幕只有一排時，同樣十個依這個時間最可能用到的順序。
  final List<String> likely;

  /// 依使用者的紀錄排的；false 是紀錄還太少，用預設的順序。
  final bool personal;
}

class CategoryUse {
  CategoryUse({this.total = 0, this.accountId, Map<int, int>? slots})
    : slots = slots ?? {};

  int total;
  String? accountId;

  /// 每半小時一格，0～47。
  final Map<int, int> slots;

  /// 一天中 [minute] 前後 90 分鐘的次數，跨過午夜也算。
  int around(int minute) {
    var sum = 0;
    for (final MapEntry(key: slot, value: count) in slots.entries) {
      final gap = (slot * 30 + 15 - minute).abs();
      if ((gap > 720 ? 1440 - gap : gap) <= 90) sum += count;
    }
    return sum;
  }

  factory CategoryUse.fromJson(Map<String, dynamic> json) => CategoryUse(
    total: json['n'] as int,
    accountId: json['a'] as String?,
    slots: {
      for (final e in (json['s'] as Map<String, dynamic>).entries)
        int.parse(e.key): e.value as int,
    },
  );

  Map<String, dynamic> toJson() => {
    'n': total,
    'a': accountId,
    's': {for (final e in slots.entries) '${e.key}': e.value},
  };
}
