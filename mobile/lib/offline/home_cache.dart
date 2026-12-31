import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../platform/secure_store.dart';

/// 上一次讀到的首頁，打開 App 還沒連上時先顯示。登出時清掉。
///
/// 裡面有金額與交易，所以和離線草稿一樣放在 [SecureStore]，不放 SharedPreferences。
class HomeCache {
  HomeCache._();

  static const _key = 'assetpilot.home-cache.v1';

  /// 測試用：代替 [SecureStore]。
  @visibleForTesting
  static Map<String, String>? overrideBackend;

  /// 只留一份。讀到別本帳本的內容就當作沒有。
  static Future<({Map<String, dynamic> body, DateTime savedAt, String ledger})?>
  read(String ledgerId) async {
    try {
      final raw = overrideBackend != null
          ? overrideBackend![_key]
          : await SecureStore.read(_key);
      if (raw == null) return null;
      final json = jsonDecode(raw) as Map<String, dynamic>;
      if (json['ledgerId'] != ledgerId) return null;
      return (
        body: json['body'] as Map<String, dynamic>,
        savedAt: DateTime.fromMillisecondsSinceEpoch(json['savedAt'] as int),
        ledger: json['ledger'] as String,
      );
    } catch (_) {
      return null; // 讀不到就等網路，不影響首頁
    }
  }

  static Future<void> write({
    required String ledgerId,
    required String ledger,
    required DateTime savedAt,
    required Map<String, dynamic> body,
  }) async {
    final raw = jsonEncode({
      'ledgerId': ledgerId,
      'ledger': ledger,
      'savedAt': savedAt.millisecondsSinceEpoch,
      'body': body,
    });
    try {
      overrideBackend != null
          ? overrideBackend![_key] = raw
          : await SecureStore.write(_key, raw);
    } catch (_) {
      // 存不進去只是下次離線時沒有內容可看。
    }
  }

  /// 引導卡收起來了，留著的那一份也不要再有。
  static Future<void> putAwayStart(String ledgerId, String name) async {
    final saved = await read(ledgerId);
    if (saved == null) return;
    if (saved.body['start'] case {'name': final kept} when kept == name) {
      await write(
        ledgerId: ledgerId,
        ledger: saved.ledger,
        savedAt: saved.savedAt,
        body: {...saved.body, 'start': null},
      );
    }
  }

  static Future<void> clear() async {
    try {
      overrideBackend != null
          ? overrideBackend!.remove(_key)
          : await SecureStore.delete(_key);
    } catch (_) {}
  }
}
