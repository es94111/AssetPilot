import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:assetpilot/home_preferences.dart';

void main() {
  test('首頁預設：最近交易在最前面，投資與目標要自己打開', () {
    final layout = HomeLayoutPreference.defaults();
    expect(layout.order, homeModuleIds);
    expect(layout.visible, [
      'recent',
      'spending',
      'netWorth',
      'upcoming',
      'heatmap',
    ]);
  });

  test('三種組合和網頁相同，看得到的一樣就算同一種', () {
    expect(HomeLayoutPreference.daily, HomeLayoutPreference.defaults());
    expect(HomeLayoutPreference.assets.visible, [
      'netWorth',
      'invest',
      'upcoming',
      'recent',
    ]);
    expect(HomeLayoutPreference.simple.visible, ['recent', 'upcoming']);
    for (final layout in [
      HomeLayoutPreference.assets,
      HomeLayoutPreference.simple,
    ]) {
      expect(layout.order.toSet(), homeModuleIds.toSet());
      expect(layout.order, hasLength(homeModuleIds.length));
    }
    final same = HomeLayoutPreference(
      order: ['goals', ...homeModuleIds.where((id) => id != 'goals')],
      hidden: const {'invest', 'goals'},
    );
    expect(same.looksLike(HomeLayoutPreference.daily), isTrue);
    expect(same.looksLike(HomeLayoutPreference.simple), isFalse);
  });

  test('首頁版面：看不懂的編號略過，少掉的補在後面', () {
    final layout = HomeLayoutPreference.tryParse({
      'order': ['goals', 'future', 'recent', 'goals', 7],
      'hidden': ['recent', 'future', null],
    })!;
    expect(layout.order.take(2), ['goals', 'recent']);
    expect(layout.order.toSet(), homeModuleIds.toSet());
    expect(layout.order, hasLength(homeModuleIds.length));
    expect(layout.hidden, {'recent'});
    expect(
      HomeLayoutPreference.tryParse(jsonDecode(jsonEncode(layout.toJson()))),
      layout,
    );
  });

  test('首頁版面格式不對就當作沒有', () {
    for (final bad in [
      null,
      'x',
      <String, Object>{},
      {'order': 'recent', 'hidden': <String>[]},
      {'order': <String>[]},
    ]) {
      expect(HomeLayoutPreference.tryParse(bad), isNull, reason: '$bad');
    }
  });

  test('這台裝置存的首頁版面壞掉時不會出錯', () async {
    SharedPreferences.setMockInitialValues({
      'assetpilot.home-layout.v2.user-a': '{invalid',
      'assetpilot.home-layout.v2.user-b': '{"order":1}',
    });
    const store = HomePreferenceStore();
    expect(await store.loadHomeLayout(userId: 'user-a'), isNull);
    expect(await store.loadHomeLayout(userId: 'user-b'), isNull);
  });

  test('不知道是誰的時候，不讀也不寫首頁與導覽設定', () async {
    const homeKey = 'assetpilot.home-layout.v2.anonymous';
    const navigationKey = 'assetpilot.primary-navigation.v1.anonymous';
    SharedPreferences.setMockInitialValues({
      homeKey: 'home',
      navigationKey: 'navigation',
    });
    const store = HomePreferenceStore();
    expect(await store.loadHomeLayout(), isNull);
    expect(await store.loadNavigation(), MobileNavigationPreference.defaults());
    await store.saveHomeLayout(HomeLayoutPreference.defaults(), pending: false);
    await store.saveNavigation(MobileNavigationPreference.defaults());

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getKeys(), {homeKey, navigationKey});
    expect(preferences.getString(homeKey), 'home');
    expect(preferences.getString(navigationKey), 'navigation');
  });

  test('navigation preference keeps supported destinations in saved order', () {
    final preference = MobileNavigationPreference.fromJson([
      'accounts',
      'future',
      'accounts',
      'reports',
    ]);

    expect(preference.destinationIds, ['accounts', 'reports']);
    expect(preference.destinationIds.toSet().length, 2);
    expect(
      preference.destinationIds.every(mobileNavigationIds.contains),
      isTrue,
    );
  });

  test('底部兩格預設是交易與投資', () {
    expect(MobileNavigationPreference.defaults().destinationIds, [
      'transactions',
      'stocks',
    ]);
  });

  test('舊的導覽設定去掉首頁後取前兩個，不夠用預設補滿', () {
    for (final (saved, expected) in [
      (['home', 'transactions', 'stocks'], ['transactions', 'stocks']),
      (['home', 'stocks', 'reports'], ['stocks', 'reports']),
      (['reports', 'home', 'budget', 'accounts'], ['reports', 'budget']),
      (['home'], ['transactions', 'stocks']),
      (['home', 'stocks'], ['stocks', 'transactions']),
      (['budget'], ['budget', 'transactions']),
    ]) {
      expect(
        MobileNavigationPreference.fromJson(saved).destinationIds,
        expected,
        reason: '$saved',
      );
    }
    expect(
      MobileNavigationPreference.fromJson('壞掉的資料'),
      MobileNavigationPreference.defaults(),
    );
  });

  test('首頁與導覽設定存在這台裝置，每個人分開', () async {
    SharedPreferences.setMockInitialValues({});
    const store = HomePreferenceStore();
    final layout = HomeLayoutPreference(
      order: homeModuleIds.reversed.toList(),
      hidden: const {'heatmap'},
    );
    final navigation = MobileNavigationPreference.fromIds([
      'reports',
      'budget',
    ]);
    await store.saveHomeLayout(layout, pending: true, userId: 'user-a');
    await store.saveNavigation(navigation, userId: 'user-a');

    const again = HomePreferenceStore();
    expect(await again.loadHomeLayout(userId: 'user-a'), (
      layout: layout,
      pending: true,
    ));
    expect(await again.loadNavigation(userId: 'user-a'), navigation);
    expect(await again.loadHomeLayout(userId: 'user-b'), isNull);
    expect(
      await again.loadNavigation(userId: 'user-b'),
      MobileNavigationPreference.defaults(),
    );

    await store.saveHomeLayout(layout, pending: false, userId: 'user-a');
    expect((await again.loadHomeLayout(userId: 'user-a'))!.pending, isFalse);
  });
}
