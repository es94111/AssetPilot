import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../platform/secure_store.dart';
import 'offline_draft_core.dart';

/// 還沒存就關掉的「記一筆」。每位使用者、每本帳本各留最後一份，下次開啟可以接續。
///
/// 內容有金額與備註，所以和離線草稿一樣放在 [SecureStore]。這裡的內容還沒有入帳，
/// 也不會自己送出。存不下來時只是少了接續，不影響記帳。
class FormDraftStore {
  FormDraftStore._();

  static const _prefix = 'assetpilot.formDraft.';

  /// 放太久的內容多半已經用不到。
  static const _keep = Duration(days: 7);

  @visibleForTesting
  static Map<String, String>? overrideBackend;

  /// 手機的加密儲存偶爾會沒有回應，不能因此擋住記帳。
  static const _patience = Duration(milliseconds: 800);

  static Future<void> _queue = Future.value();

  /// 寫入一個接一個，先關閉再開啟時才不會互相蓋掉。
  static Future<T?> _run<T>(Future<T?> Function() action) {
    final result = _queue
        .timeout(_patience, onTimeout: () {})
        .then((_) => action().timeout(_patience))
        .then<T?>((value) => value, onError: (_) => null);
    _queue = result.then((_) {});
    return result;
  }

  static Future<Map<String, dynamic>> _all(String userId) async {
    final key = '$_prefix$userId';
    final text = overrideBackend != null
        ? overrideBackend![key]
        : await SecureStore.read(key);
    if (text == null || text.isEmpty) return {};
    try {
      return jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  static Future<void> _write(String userId, Map<String, dynamic> all) async {
    final key = '$_prefix$userId';
    final backend = overrideBackend;
    if (all.isEmpty) {
      backend != null ? backend.remove(key) : await SecureStore.delete(key);
    } else {
      final text = jsonEncode(all);
      backend != null
          ? backend[key] = text
          : await SecureStore.write(key, text);
    }
  }

  static String _bucket(String ledgerId) =>
      isPersonalLedgerId(ledgerId) ? 'personal' : ledgerId;

  /// 確認使用者以後，把還不知道是誰時留的內容搬過去。已經有的不蓋掉。
  static Future<void> adopt(String from, String to) => _run(() async {
    final waiting = await _all(from);
    if (waiting.isEmpty) return;
    await _write(to, {...waiting, ...await _all(to)});
    await _write(from, {});
  });

  static Future<Map<String, dynamic>?> load(String userId, String ledgerId) =>
      _run(() async {
        if (userId.isEmpty) return null;
        final item = (await _all(userId))[_bucket(ledgerId)];
        if (item is! Map<String, dynamic>) return null;
        final saved = DateTime.tryParse('${item['savedAt']}');
        final old = saved == null || DateTime.now().difference(saved) > _keep;
        return old ? null : item;
      });

  static Future<void> save(
    String userId,
    String ledgerId,
    Map<String, dynamic> draft,
  ) => _run(() async {
    if (userId.isEmpty) return;
    final all = await _all(userId);
    all[_bucket(ledgerId)] = {
      ...draft,
      'savedAt': DateTime.now().toIso8601String(),
    };
    await _write(userId, all);
  });

  static Future<void> clear(String userId, String ledgerId) => _run(() async {
    if (userId.isEmpty) return;
    final all = await _all(userId);
    if (all.remove(_bucket(ledgerId)) != null) await _write(userId, all);
  });

  /// 刪除帳號時清掉這位使用者的全部內容。
  static Future<void> clearUser(String userId) =>
      _run(() => _write(userId, {}));
}
