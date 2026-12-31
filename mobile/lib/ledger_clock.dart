import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'offline/offline_draft_core.dart' show isPersonalLedgerId;

/// 帳本時區的現在時間。出國時手機的「今天」可能和帳本差一天。
///
/// App 沒有時區資料庫，所以從伺服器回報的當地時間推算和 UTC 差多少，記在這台
/// 裝置上，登出時清掉。還沒問到時用手機的時間。
class LedgerClock {
  LedgerClock._();

  static const _prefix = 'assetpilot.ledgerClock.v2.';

  /// 夏令時間會變，所以隔一段時間重新問一次。
  static const _fresh = Duration(hours: 6);

  static final Map<String, _Zone> _zones = {};

  /// 什麼時候發現伺服器還沒有這個功能。每次打開記一筆都問也不會有，隔一陣子再問。
  static DateTime? _oldServerAt;
  static const _askAgain = Duration(minutes: 10);

  @visibleForTesting
  static DateTime Function()? overrideUtcNow;

  @visibleForTesting
  static void reset() {
    _zones.clear();
    _oldServerAt = null;
  }

  static final _day = ValueNotifier<DateTime>(today());

  /// 帳本時區的今天。學到時區、換帳本、App 回到前景或過了午夜時會變，
  /// 沒有自己選日期的畫面要跟著換。
  static ValueListenable<DateTime> get day => _day;

  /// 重新算一次今天是幾號。
  static void tick() => _day.value = today();

  /// 離下一次換日還有多久。
  static Duration get untilTomorrow {
    final moment = now();
    return DateTime(
          moment.year,
          moment.month,
          moment.day + 1,
        ).difference(moment) +
        const Duration(seconds: 1);
  }

  static DateTime _utcNow() => overrideUtcNow?.call() ?? DateTime.now().toUtc();

  /// 現在，和伺服器給的時間同樣是毫秒數。
  static int get nowMs => _utcNow().millisecondsSinceEpoch;

  /// 個人帳本有時是空字串、有時是 `personal:<使用者>`，都是同一本。
  static String get _key => _keyOf(ApiClient.instance.activeLedgerId);

  static String _keyOf(String ledgerId) =>
      '$_prefix${isPersonalLedgerId(ledgerId) ? 'personal' : ledgerId}';

  static Duration get _deviceOffset => DateTime.now().timeZoneOffset;

  /// 帳本時區的年月日時分，以沒有時區的 `DateTime` 表示。
  static DateTime now() => at(_utcNow());

  static DateTime at(DateTime moment) {
    final local = moment.toUtc().add(_zones[_key]?.offset ?? _deviceOffset);
    return DateTime(
      local.year,
      local.month,
      local.day,
      local.hour,
      local.minute,
    );
  }

  static DateTime today() => LedgerDate.dateOnly(now());

  /// 讀出上次記住的時差。剛開 App、還沒連上伺服器時也用得到。
  static Future<void> restore() async {
    final key = _key;
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = _Zone.fromJson(preferences.getString(key));
      if (saved != null) _zones[key] ??= saved;
    } catch (_) {
      // 讀不到就先用手機的時差。
    }
    tick();
  }

  /// 登出時忘掉，下一位使用者的時區可能不同。
  static Future<void> forget() async {
    _zones.clear();
    final preferences = await SharedPreferences.getInstance();
    for (final key in preferences.getKeys().toList()) {
      if (key.startsWith(_prefix)) await preferences.remove(key);
    }
  }

  /// 太舊時向伺服器再問一次。失敗時維持原本的值。
  static Future<void> refresh() async {
    await restore();
    final known = _zones[_key];
    if (known != null &&
        _utcNow().difference(known.at).abs() < _fresh &&
        known.device == _deviceOffset) {
      return;
    }
    final key = _key;
    final old = _oldServerAt;
    if (old != null && _utcNow().difference(old).abs() < _askAgain) return;
    try {
      await _learn(key, await ApiClient.instance.ledgerNow());
      _oldServerAt = null;
    } on ApiException catch (error) {
      if (error.serverOld) _oldServerAt = _utcNow();
    } catch (_) {
      // 問不到時用上次的時差或手機的時間。
    }
  }

  /// 從剛收到的首頁資料學到時差，就不用另外再問一次。
  ///
  /// [ledgerId] 是這份資料屬於哪本帳。回應比較慢時 App 可能已經換到別本，
  /// 不能記到那一本去。
  static Future<void> learn(
    Map<String, dynamic> home, {
    String? ledgerId,
  }) async {
    try {
      await _learn(ledgerId == null ? _key : _keyOf(ledgerId), home);
    } catch (_) {
      // 只是少記一次，下次再學。
    }
  }

  static Future<void> _learn(String key, Map<String, dynamic> home) async {
    final today = DateTime.tryParse('${home['today']}T00:00:00Z');
    final hour = home['hour'];
    if (today == null || hour is! num) return;
    final utc = _utcNow();
    final gap = today.difference(utc).inSeconds + (hour * 3600).round();
    // 時區都是 15 分鐘的倍數，網路延遲在四捨五入時就消掉了。
    final offset = Duration(minutes: (gap / 900).round() * 15);
    if (offset.abs() > const Duration(hours: 15)) return;
    final zone = _Zone(offset, _deviceOffset, utc);
    _zones[key] = zone;
    tick();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(key, zone.toJson());
  }
}

class LedgerDate {
  static DateTime dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  static String ymd(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

class _Zone {
  const _Zone(this.offset, this.device, this.at);

  final Duration offset;

  /// 問的時候手機的時差。手機換時區時表示人在移動，要重新問。
  final Duration device;
  final DateTime at;

  static _Zone? fromJson(String? text) {
    if (text == null) return null;
    final json = jsonDecode(text) as Map<String, dynamic>;
    return _Zone(
      Duration(minutes: json['offset'] as int),
      Duration(minutes: json['device'] as int),
      DateTime.fromMillisecondsSinceEpoch(json['at'] as int, isUtc: true),
    );
  }

  String toJson() => jsonEncode({
    'offset': offset.inMinutes,
    'device': device.inMinutes,
    'at': at.millisecondsSinceEpoch,
  });
}
