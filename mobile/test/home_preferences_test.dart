import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:assetpilot/home_preferences.dart';

void main() {
  test('homepage defaults put amounts, the heatmap, categories, and recent entries first', () {
    final preference = HomeLayoutPreference.defaults();

    expect(preference.moduleOrder.take(4), [
      'summary',
      'heatmap',
      'categories',
      'recent',
    ]);
    expect(preference.hiddenModules, isEmpty);
  });

  test('homepage preference roundtrip keeps edits and adds newly supported modules', () {
    final preference = HomeLayoutPreference.fromJson({
      'moduleOrder': ['categories', 'heatmap', 'categories', 'future'],
      'hiddenModules': ['heatmap', 'future'],
    });

    expect(preference.moduleOrder.take(2), ['categories', 'heatmap']);
    expect(preference.moduleOrder.toSet(), homeModuleIds.toSet());
    expect(preference.hiddenModules, {'heatmap'});
    final roundtrip = HomeLayoutPreference.fromJson(
      jsonDecode(jsonEncode(preference.toJson())) as Map<String, dynamic>,
    );
    expect(roundtrip, preference);
  });

  test('navigation preference keeps four known destinations and fills missing defaults', () {
    final preference = MobileNavigationPreference.fromJson([
      'accounts',
      'future',
      'accounts',
      'reports',
    ]);

    expect(preference.destinationIds, [
      'accounts',
      'reports',
      'home',
      'transactions',
    ]);
    expect(preference.destinationIds.toSet().length, 4);
    expect(
      preference.destinationIds.every(mobileNavigationIds.contains),
      isTrue,
    );
  });

  test('preferences survive a new store instance on this device', () async {
    SharedPreferences.setMockInitialValues({});
    const store = HomePreferenceStore();
    final layout = HomeLayoutPreference.fromJson({
      'moduleOrder': ['recent', 'summary', 'heatmap', 'categories', 'assets'],
      'hiddenModules': ['assets'],
    });
    final navigation = MobileNavigationPreference.fromIds([
      'reports',
      'transactions',
      'budget',
      'accounts',
    ]);

    await store.saveHomeLayout(layout, userId: 'user-a');
    await store.saveNavigation(navigation, userId: 'user-a');

    expect(
      await const HomePreferenceStore().loadHomeLayout(userId: 'user-a'),
      layout,
    );
    expect(
      await const HomePreferenceStore().loadNavigation(userId: 'user-a'),
      navigation,
    );
  });

  test(
    'different users have separate homepage and navigation preferences',
    () async {
      SharedPreferences.setMockInitialValues({});
      const store = HomePreferenceStore();
      final layout = HomeLayoutPreference.fromJson({
        'moduleOrder': ['recent', 'summary', 'heatmap', 'categories', 'assets'],
        'hiddenModules': ['assets'],
      });
      final navigation = MobileNavigationPreference.fromIds([
        'reports',
        'transactions',
        'budget',
        'accounts',
      ]);

      await store.saveHomeLayout(layout, userId: 'user-a');
      await store.saveNavigation(navigation, userId: 'user-a');

      expect(
        await store.loadHomeLayout(userId: 'user-b'),
        HomeLayoutPreference.defaults(),
      );
      expect(
        await store.loadNavigation(userId: 'user-b'),
        MobileNavigationPreference.defaults(),
      );
      expect(await store.loadHomeLayout(userId: 'user-a'), layout);
      expect(await store.loadNavigation(userId: 'user-a'), navigation);
    },
  );
}
