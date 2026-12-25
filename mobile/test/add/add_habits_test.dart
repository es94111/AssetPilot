import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/add/add_habits.dart';
import 'package:flutter_test/flutter_test.dart';

import 'add_harness.dart';

void main() {
  setUpAdd();
  final today = DateTime(2026, 12, 24);
  final categories = [
    for (final row in fixtureCategories()) Category.fromJson(row),
  ];
  List<Txn> rows(List<Map<String, dynamic>> list) => [
    for (final row in list) Txn.fromJson(row),
  ];

  test('第一排跟著時間，第二排固定，兩排不重複', () async {
    // 帳本時區先問過伺服器，建立時間才會對到正確的小時。
    await fixtureZone();
    final habits = AddHabits.from(rows(fixtureHistory()), today: today);
    final noon = habits.arrange(
      'expense',
      categories,
      DateTime(2026, 12, 24, 15),
    );
    final night = habits.arrange(
      'expense',
      categories,
      DateTime(2026, 12, 24, 20),
    );
    expect(noon.now.first, '點心');
    expect(night.now.first, '日用品');
    expect(noon.fixed, night.fixed);
    expect(noon.fixed, containsAll(['早餐', '午餐', '晚餐', '咖啡', '捷運']));
    expect({...noon.now, ...noon.fixed}, hasLength(10));
    expect(noon.likely.first, '咖啡');
    expect(night.likely.first, '晚餐');
  });

  test('紀錄太少時用預設，早午晚餐在前', () {
    final order = AddHabits.from(
      rows([past('衣服', '2026-12-20')]),
      today: today,
    ).arrange('expense', categories, DateTime(2026, 12, 24, 12));
    expect(order.personal, isFalse);
    expect(order.now.take(3), ['早餐', '午餐', '晚餐']);
  });

  test('固定的那排同一個月不換', () {
    final first = AddHabits.from(rows(fixtureHistory()), today: today);
    final changed = [
      ...fixtureHistory(),
      for (var i = 0; i < 40; i++) past('衣服', '2026-12-24'),
    ];
    final later = AddHabits.from(rows(changed), today: today, previous: first);
    expect(later.pinned['expense'], first.pinned['expense']);
    final january = AddHabits.from(
      rows(changed),
      today: DateTime(2027, 1, 2),
      previous: first,
    );
    expect(january.pinned['expense'], contains('衣服'));
  });

  test('事後補記、固定收支與手續費不影響時段', () async {
    await fixtureZone();
    final late = past('衣服', '2026-12-10')
      ..['createdAt'] = DateTime.utc(2026, 12, 20, 6).millisecondsSinceEpoch;
    final habits = AddHabits.from(
      rows([
        late,
        past('停車', '2026-12-10')..['sourceRecurringId'] = 'r',
        past('加油', '2026-12-10')..['isFxFee'] = true,
      ]),
      today: today,
    );
    expect(habits.uses['衣服']!.slots, isEmpty);
    expect(habits.uses.keys, ['衣服']);
  });

  test('每個分類記住最近一次的帳戶，存起來再讀回一樣', () async {
    final habits = AddHabits.from(
      rows([
        past('咖啡', '2026-12-23', account: '薪轉戶'),
        past('咖啡', '2026-12-01'),
      ]),
      today: today,
    );
    expect(habits.accountOf('咖啡'), '薪轉戶');
    await habits.save('u.');
    final loaded = (await AddHabits.load('u.'))!;
    expect(loaded.accountOf('咖啡'), '薪轉戶');
    expect(loaded.pinnedMonth, '2026-12');
  });
}
