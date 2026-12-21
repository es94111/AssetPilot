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

  test('legacy dashboard layout is used only when this account has no saved layout', () async {
    SharedPreferences.setMockInitialValues({});
    const store = HomePreferenceStore();
    var legacyReads = 0;
    final legacy = {
      'moduleOrder': ['spending', 'summary', 'recent'],
      'hiddenModules': ['assets'],
    };

    final imported = await store.loadHomeLayout(
      userId: 'user-a',
      loadLegacyLayout: () async {
        legacyReads++;
        return legacy;
      },
    );
    expect(imported.moduleOrder.take(3), ['summary', 'categories', 'recent']);
    expect(imported.hiddenModules, {'assets'});
    expect(legacyReads, 1);

    final restoredDefaults = HomeLayoutPreference.defaults();
    await store.saveHomeLayout(restoredDefaults, userId: 'user-a');
    final savedDefaults = await store.loadHomeLayout(
      userId: 'user-a',
      loadLegacyLayout: () async {
        legacyReads++;
        return legacy;
      },
    );
    expect(savedDefaults, restoredDefaults);
    expect(legacyReads, 1);
  });

  test(
    'server first-run fallback does not hide Flutter recent transactions',
    () async {
      SharedPreferences.setMockInitialValues({});
      const store = HomePreferenceStore();
      final response = {
        // Rows created before personalization carry a timestamp too.
        'updatedAt': 1734567890000,
        'layout': {
          'moduleOrder': [
            'summary',
            'heatmap',
            'spending',
            'recent',
            'assets',
            'attention',
            'whyChanged',
            'cashOutlook',
            'savingsScenario',
            'goalReminders',
            'portfolioHealth',
            'incomeRecent',
          ],
          'hiddenModules': [
            'attention',
            'whyChanged',
            'cashOutlook',
            'savingsScenario',
            'goalReminders',
            'portfolioHealth',
            'incomeRecent',
          ],
        },
      };

      final loaded = await store.loadHomeLayout(
        userId: 'user-a',
        loadLegacyLayout: () async =>
            legacyDashboardLayoutFromPreferenceResponse(response),
      );

      expect(loaded, HomeLayoutPreference.defaults());
      expect(loaded.isVisible('recent'), isTrue);
    },
  );

  test('valid saved and pre-timestamp legacy layouts remain available', () {
    final legacy = {
      'moduleOrder': ['spending', 'summary', 'recent'],
      'hiddenModules': ['assets'],
    };

    expect(
      legacyDashboardLayoutFromPreferenceResponse({
        'layout': legacy,
        'updatedAt': 42,
      }),
      legacy,
    );
    expect(
      legacyDashboardLayoutFromPreferenceResponse({
        'layout': legacy,
        'updatedAt': 0,
      }),
      legacy,
    );
  });

  test(
    'invalid local dashboard layout falls back to the validated legacy layout',
    () async {
      SharedPreferences.setMockInitialValues({
        'assetpilot.home-layout.v1.user-a': '{invalid',
      });
      final layout = await const HomePreferenceStore().loadHomeLayout(
        userId: 'user-a',
        loadLegacyLayout: () async => {
          'moduleOrder': ['assets', 'spending'],
          'hiddenModules': ['recent'],
        },
      );

      expect(layout.moduleOrder.take(3), ['summary', 'assets', 'categories']);
      expect(layout.hiddenModules, {'recent'});
    },
  );

  test(
    'legacy incomeRecent is mapped to the recent module and stays hidden',
    () {
      final layout = HomeLayoutPreference.fromLegacyDashboardLayout({
        'moduleOrder': ['assets', 'incomeRecent', 'spending'],
        'hiddenModules': ['incomeRecent'],
      });

      expect(layout, isNotNull);
      final mapped = layout!;
      expect(mapped.moduleOrder.take(4), [
        'summary',
        'assets',
        'recent',
        'categories',
      ]);
      expect(mapped.hiddenModules, {'recent'});
    },
  );

  test(
    'unknown account never reads or writes shared anonymous preferences',
    () async {
      const anonymousHomeKey = 'assetpilot.home-layout.v1.anonymous';
      const anonymousNavigationKey =
          'assetpilot.primary-navigation.v1.anonymous';
      final previousLayout = jsonEncode({
        'moduleOrder': ['assets'],
        'hiddenModules': ['summary'],
      });
      final previousNavigation = jsonEncode(['accounts', 'reports']);
      SharedPreferences.setMockInitialValues({
        anonymousHomeKey: previousLayout,
        anonymousNavigationKey: previousNavigation,
      });

      const store = HomePreferenceStore();
      var legacyReads = 0;
      final layout = await store.loadHomeLayout(
        userId: '',
        loadLegacyLayout: () async {
          legacyReads++;
          return {
            'moduleOrder': ['spending'],
            'hiddenModules': [],
          };
        },
      );
      final navigation = await store.loadNavigation(userId: '');
      await store.saveHomeLayout(layout, userId: '');
      await store.saveNavigation(navigation, userId: '');

      final preferences = await SharedPreferences.getInstance();
      expect(layout, HomeLayoutPreference.defaults());
      expect(navigation, MobileNavigationPreference.defaults());
      expect(legacyReads, 0);
      expect(preferences.getString(anonymousHomeKey), previousLayout);
      expect(preferences.getString(anonymousNavigationKey), previousNavigation);
    },
  );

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

  test('default navigation preserves the existing home, bookkeeping, and stock entries', () {
    expect(MobileNavigationPreference.defaults().destinationIds, [
      'home',
      'transactions',
      'stocks',
    ]);
  });

  test('custom navigation keeps a shorter saved selection', () {
    expect(
      MobileNavigationPreference.fromJson(['home', 'stocks', 'reports'])
          .destinationIds,
      ['home', 'stocks', 'reports'],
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
