import 'package:flutter/foundation.dart';

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 首頁的模組，順序就是預設順序。編號和伺服器的 `/api/user/settings/home` 相同。
const List<String> homeModuleIds = [
  'recent',
  'spending',
  'netWorth',
  'upcoming',
  'heatmap',
  'invest',
  'goals',
];

/// 手機底部可以自選的目的地。首頁、記一筆、更多的位置固定，不在這裡。
const List<String> mobileNavigationIds = [
  'transactions',
  'accounts',
  'stocks',
  'budget',
  'reports',
];

const List<String> defaultMobileNavigationIds = ['transactions', 'stocks'];

/// 底部有幾格可以自選。
const int mobileNavigationSlots = 2;

String? _preferenceKey(String key, String userId) {
  final normalizedId = userId.trim();
  if (normalizedId.isEmpty) return null;
  return '$key.${Uri.encodeComponent(normalizedId)}';
}

class HomePreferenceStore {
  const HomePreferenceStore();

  static const _homeKey = 'assetpilot.home-layout.v2';

  /// 這台裝置上次用的首頁版面。伺服器才是準的，這份給還沒連上時先用。
  /// `pending` 是改過但還沒存到伺服器。
  Future<({HomeLayoutPreference layout, bool pending})?> loadHomeLayout({
    String userId = '',
  }) async {
    final key = _preferenceKey(_homeKey, userId);
    if (key == null) return null;
    final raw = (await SharedPreferences.getInstance()).getString(key);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      final layout = HomeLayoutPreference.tryParse(json);
      if (layout == null) return null;
      return (layout: layout, pending: json['pending'] == true);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveHomeLayout(
    HomeLayoutPreference layout, {
    required bool pending,
    String userId = '',
  }) async {
    final key = _preferenceKey(_homeKey, userId);
    if (key == null) return;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      key,
      jsonEncode({...layout.toJson(), 'pending': pending}),
    );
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

/// 首頁有哪些模組、怎麼排。主數字、小卡與待處理固定在最上面，不在這裡。
class HomeLayoutPreference {
  /// 全部模組的順序，包含沒有打開的。
  final List<String> order;
  final Set<String> hidden;

  HomeLayoutPreference({
    required List<String> order,
    required Set<String> hidden,
  }) : order = List.unmodifiable(order),
       hidden = Set.unmodifiable(hidden);

  /// 和伺服器的預設相同：投資與目標要自己打開。
  factory HomeLayoutPreference.defaults() => HomeLayoutPreference(
    order: homeModuleIds,
    hidden: const {'invest', 'goals'},
  );

  /// 只打開 [shown]，照這個順序，其他的排在後面。
  factory HomeLayoutPreference._only(List<String> shown) {
    final rest = homeModuleIds.where((id) => !shown.contains(id));
    return HomeLayoutPreference(
      order: [...shown, ...rest],
      hidden: rest.toSet(),
    );
  }

  /// 三種現成的組合，和網頁相同。
  static final daily = HomeLayoutPreference.defaults();
  static final assets = HomeLayoutPreference._only([
    'netWorth',
    'invest',
    'upcoming',
    'recent',
  ]);
  static final simple = HomeLayoutPreference._only(['recent', 'upcoming']);

  /// 看得到的模組和順序都一樣，關掉的那些怎麼排沒有關係。
  bool looksLike(HomeLayoutPreference other) =>
      listEquals(visible.toList(), other.visible.toList());

  /// 看不懂的編號略過，少掉的補在後面。格式不對時回傳 null。
  static HomeLayoutPreference? tryParse(dynamic json) {
    if (json is! Map || json['order'] is! List || json['hidden'] is! List) {
      return null;
    }
    Iterable<String> known(dynamic value) =>
        (value as List).whereType<String>().where(homeModuleIds.contains);
    return HomeLayoutPreference(
      order: {...known(json['order']), ...homeModuleIds}.toList(),
      hidden: known(json['hidden']).toSet(),
    );
  }

  Map<String, dynamic> toJson() => {'order': order, 'hidden': hidden.toList()};

  bool isVisible(String id) => !hidden.contains(id);

  /// 打開的模組，照順序。
  Iterable<String> get visible => order.where(isVisible);

  @override
  bool operator ==(Object other) =>
      other is HomeLayoutPreference &&
      listEquals(other.order, order) &&
      setEquals(other.hidden, hidden);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(order), Object.hashAllUnordered(hidden));
}

/// 手機底部自選的兩格，左邊在前。
class MobileNavigationPreference {
  final List<String> destinationIds;

  MobileNavigationPreference._(List<String> ids)
    : destinationIds = List.unmodifiable(ids);

  factory MobileNavigationPreference.defaults() =>
      MobileNavigationPreference._(defaultMobileNavigationIds);

  factory MobileNavigationPreference.fromIds(List<String> ids) =>
      MobileNavigationPreference.fromJson(ids);

  /// 舊版存的是 1～4 個、可能包含首頁。這裡去掉首頁後取前兩個，不夠的用預設補滿。
  factory MobileNavigationPreference.fromJson(dynamic value) {
    final saved = value is List
        ? value.whereType<String>().where(mobileNavigationIds.contains)
        : const <String>[];
    return MobileNavigationPreference._(
      {
        ...saved,
        ...defaultMobileNavigationIds,
      }.take(mobileNavigationSlots).toList(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MobileNavigationPreference &&
      listEquals(other.destinationIds, destinationIds);

  @override
  int get hashCode => Object.hashAll(destinationIds);
}
