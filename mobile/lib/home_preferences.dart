import 'package:flutter/foundation.dart';

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

const List<String> homeModuleIds = [
  'summary',
  'heatmap',
  'categories',
  'recent',
  'assets',
];

const List<String> mobileNavigationIds = [
  'home',
  'transactions',
  'stocks',
  'budget',
  'accounts',
  'reports',
];

const List<String> defaultMobileNavigationIds = [
  'home',
  'transactions',
  'stocks',
];

String? _preferenceKey(String key, String userId) {
  final normalizedId = userId.trim();
  if (normalizedId.isEmpty) return null;
  return '$key.${Uri.encodeComponent(normalizedId)}';
}

class HomePreferenceStore {
  const HomePreferenceStore();

  Future<HomeLayoutPreference?> loadSavedHomeLayout({
    String userId = '',
  }) async {
    final key = _preferenceKey('assetpilot.home-layout.v1', userId);
    if (key == null) return null;
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(key);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map ||
          decoded['moduleOrder'] is! List ||
          decoded['hiddenModules'] is! List) {
        return null;
      }
      return HomeLayoutPreference.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<HomeLayoutPreference> loadHomeLayout({
    String userId = '',
    Future<dynamic> Function()? loadLegacyLayout,
  }) async {
    if (_preferenceKey('assetpilot.home-layout.v1', userId) == null) {
      return HomeLayoutPreference.defaults();
    }
    final saved = await loadSavedHomeLayout(userId: userId);
    if (saved != null) return saved;
    if (loadLegacyLayout != null) {
      try {
        final legacy = HomeLayoutPreference.fromLegacyDashboardLayout(
          await loadLegacyLayout(),
        );
        if (legacy != null) return legacy;
      } catch (_) {
        // Offline or unavailable legacy settings keep the app on its defaults.
      }
    }
    return HomeLayoutPreference.defaults();
  }

  Future<void> saveHomeLayout(
    HomeLayoutPreference preference, {
    String userId = '',
  }) async {
    final key = _preferenceKey('assetpilot.home-layout.v1', userId);
    if (key == null) return;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(key, jsonEncode(preference.toJson()));
  }

  Future<MobileNavigationPreference> loadNavigation({
    String userId = '',
  }) async {
    final key = _preferenceKey('assetpilot.primary-navigation.v1', userId);
    if (key == null) return MobileNavigationPreference.defaults();
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(key);
    if (raw == null) return MobileNavigationPreference.defaults();
    try {
      return MobileNavigationPreference.fromJson(jsonDecode(raw));
    } catch (_) {
      return MobileNavigationPreference.defaults();
    }
  }

  Future<void> saveNavigation(
    MobileNavigationPreference preference, {
    String userId = '',
  }) async {
    final key = _preferenceKey('assetpilot.primary-navigation.v1', userId);
    if (key == null) return;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(key, jsonEncode(preference.destinationIds));
  }
}

dynamic legacyDashboardLayoutFromPreferenceResponse(dynamic response) {
  if (response is! Map || response['layout'] is! Map) return null;
  final layout = response['layout'];
  final converted = HomeLayoutPreference.fromLegacyDashboardLayout(layout);
  if (converted == null) return null;

  final rawUpdatedAt = response['updatedAt'];
  final updatedAt = rawUpdatedAt is num
      ? rawUpdatedAt.toDouble()
      : double.tryParse('$rawUpdatedAt') ?? 0;
  if (updatedAt.isFinite && updatedAt > 0) return layout;

  // The server normalizes a missing/invalid legacy row to the Web first-run
  // defaults. That value is not a saved preference for Flutter; preserve the
  // native defaults in that case. Other valid legacy layouts remain usable
  // even when their historical version predates the timestamp column.
  final noLegacyLayout = HomeLayoutPreference(
    moduleOrder: homeModuleIds,
    hiddenModules: const {'recent'},
  );
  return converted == noLegacyLayout ? null : layout;
}

List<String> _normalizedIds(
  dynamic value,
  List<String> allowed,
  List<String> defaults,
) {
  final raw = value is List ? value : const [];
  final result = <String>[];
  for (final item in raw) {
    if (item is String && allowed.contains(item) && !result.contains(item)) {
      result.add(item);
    }
  }
  for (final item in defaults) {
    if (result.length == defaults.length) break;
    if (!result.contains(item)) result.add(item);
  }
  for (final item in allowed) {
    if (result.length == allowed.length) break;
    if (!result.contains(item)) result.add(item);
  }
  return result;
}

class HomeLayoutPreference {
  final List<String> moduleOrder;
  final Set<String> hiddenModules;

  HomeLayoutPreference({
    required List<String> moduleOrder,
    required Set<String> hiddenModules,
  }) : moduleOrder = List.unmodifiable(moduleOrder),
       hiddenModules = Set.unmodifiable(hiddenModules);

  factory HomeLayoutPreference.defaults() =>
      HomeLayoutPreference(moduleOrder: homeModuleIds, hiddenModules: const {});

  factory HomeLayoutPreference.fromJson(dynamic json) {
    final map = json is Map ? json : const {};
    final order = _normalizedIds(
      map['moduleOrder'],
      homeModuleIds,
      homeModuleIds,
    );
    final rawHidden = map['hiddenModules'] is List
        ? map['hiddenModules'] as List
        : const [];
    final hidden = rawHidden
        .whereType<String>()
        .where(homeModuleIds.contains)
        .toSet();
    return HomeLayoutPreference(moduleOrder: order, hiddenModules: hidden);
  }

  static HomeLayoutPreference? fromLegacyDashboardLayout(dynamic json) {
    if (json is! Map ||
        json['moduleOrder'] is! List ||
        json['hiddenModules'] is! List) {
      return null;
    }
    List<String> mapIds(dynamic value) => (value as List)
        .whereType<String>()
        .map(
          (id) => switch (id) {
            'spending' => 'categories',
            'incomeRecent' => 'recent',
            _ => id,
          },
        )
        .toList();
    final mapped = HomeLayoutPreference.fromJson({
      'moduleOrder': mapIds(json['moduleOrder']),
      'hiddenModules': mapIds(json['hiddenModules']),
    });
    return HomeLayoutPreference(
      moduleOrder: [
        'summary',
        ...mapped.moduleOrder.where((id) => id != 'summary'),
      ],
      hiddenModules: mapped.hiddenModules,
    );
  }

  Map<String, dynamic> toJson() => {
    'moduleOrder': moduleOrder,
    'hiddenModules': hiddenModules.toList(),
  };

  bool isVisible(String id) => !hiddenModules.contains(id);

  @override
  bool operator ==(Object other) =>
      other is HomeLayoutPreference &&
      listEquals(other.moduleOrder, moduleOrder) &&
      setEquals(other.hiddenModules, hiddenModules);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(moduleOrder), Object.hashAll(hiddenModules));
}

class MobileNavigationPreference {
  final List<String> destinationIds;

  MobileNavigationPreference._(List<String> ids)
    : destinationIds = List.unmodifiable(ids);

  factory MobileNavigationPreference.defaults() =>
      MobileNavigationPreference._(defaultMobileNavigationIds);

  factory MobileNavigationPreference.fromIds(List<String> ids) =>
      MobileNavigationPreference.fromJson(ids);

  factory MobileNavigationPreference.fromJson(dynamic value) {
    final allowed = mobileNavigationIds.toSet();
    final result = <String>[];
    if (value is List) {
      for (final item in value) {
        if (item is String &&
            allowed.contains(item) &&
            !result.contains(item) &&
            result.length < 4) {
          result.add(item);
        }
      }
    }
    return MobileNavigationPreference._(
      result.isEmpty ? defaultMobileNavigationIds : result,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MobileNavigationPreference &&
      listEquals(other.destinationIds, destinationIds);

  @override
  int get hashCode => Object.hashAll(destinationIds);
}
