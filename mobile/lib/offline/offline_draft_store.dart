import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../platform/offline_photo_vault.dart';
import '../platform/secure_store.dart';
import 'offline_draft_core.dart';

/// 離線草稿的持久化儲存。
///
/// 存放位置與保護方式：
/// - 草稿含金額、日期、分類、帳戶與備註等財務內容，因此**不**放在
///   SharedPreferences（明文）而放在 [SecureStore]：
///   Android 走 Keystore 加密的偏好儲存，iOS 走 Keychain。
/// - 草稿依「使用者 id + 帳本 id」分檔存放，切換帳號或帳本時不會互相看到
///   對方的草稿，也不會把前一帳號的草稿送出（計畫書 5.5）。
/// - 登出時保留草稿（讓同一帳號下次登入可恢復），但下一位使用者登入時
///   只會讀到自己的分檔；離開本機的最後一道防線是分檔本身。
class OfflineDraftStore {
  OfflineDraftStore._();

  static const _keyPrefix = 'assetpilot.offlineDrafts.';
  static const _namesPrefix = 'assetpilot.offlineDraftLedgers.';
  static const _indexKey = 'assetpilot.offlineDrafts.index';
  static const _lastUserIdKey = 'assetpilot.offlineDrafts.lastUserId';

  /// 這次登入的代號，還不知道使用者是誰時用來分檔。登出就刪除。
  static const _sessionKey = 'assetpilot.offlineDrafts.session';

  /// 測試用：覆寫儲存後端（[SecureStore] 的鍵值對）。
  @visibleForTesting
  static Map<String, String>? get overrideBackend => _backend;
  static set overrideBackend(Map<String, String>? value) {
    _backend = value;
    _tail = null;
  }

  static Map<String, String>? _backend;

  static Future<void>? _tail;

  /// 讀出、修改、寫回要一次做完。兩件事同時進行時，後寫的才不會蓋掉先寫的。
  static Future<T> _locked<T>(Future<T> Function() action) async {
    final before = _tail;
    final done = Completer<void>();
    final mine = _tail = done.future;
    // 前一件卡住太久時不再等，不能讓之後的草稿都存不進去。
    if (before != null) {
      await before.timeout(const Duration(seconds: 10), onTimeout: () {});
    }
    try {
      return await action();
    } finally {
      if (identical(_tail, mine)) _tail = null;
      done.complete();
    }
  }

  static Future<Map<String, String>> _readAll() async {
    if (_backend != null) return {..._backend!};
    final index = await SecureStore.read(_indexKey);
    if (index == null || index.isEmpty) return {};
    final out = <String, String>{};
    for (final key in index.split('|')) {
      if (key.isEmpty) continue;
      final value = await SecureStore.read(key);
      if (value != null) out[key] = value;
    }
    return out;
  }

  static Future<void> _writeAll(Map<String, String> data) async {
    if (_backend != null) {
      _backend = {...data};
      return;
    }
    final previousKeys = (await SecureStore.read(_indexKey) ?? '')
        .split('|')
        .where((key) => key.isNotEmpty)
        .toSet();
    // 先寫各分檔，再更新索引；索引是最後一道保險，寫入中途中斷時
    // 舊索引仍指向可讀的舊資料。
    for (final entry in data.entries) {
      await SecureStore.write(entry.key, entry.value);
    }
    for (final key in previousKeys.difference(data.keys.toSet())) {
      await SecureStore.delete(key);
    }
    final index = data.keys.join('|');
    if (index.isEmpty) {
      await SecureStore.delete(_indexKey);
    } else {
      await SecureStore.write(_indexKey, index);
    }
  }

  /// 某位使用者在某個帳本下的分檔鍵。
  static String _bucketKey(String userId, String ledgerId) =>
      '$_keyPrefix${userId.isEmpty ? 'anon' : userId}.'
      '${isPersonalLedgerId(ledgerId) ? 'personal' : ledgerId}';

  /// 同一本帳的所有分檔鍵。舊版把從清單選回來的個人帳本另外存成一份。
  static List<String> _bucketKeys(
    Map<String, String> all,
    String userId,
    String ledgerId,
  ) {
    final key = _bucketKey(userId, ledgerId);
    return [
      key,
      if (isPersonalLedgerId(ledgerId))
        ...all.keys.where((k) => k.startsWith('$key:')),
    ];
  }

  static List<OfflineDraft> _read(
    Map<String, String> all,
    Iterable<String> keys,
  ) {
    final drafts = <String, OfflineDraft>{};
    for (final key in keys) {
      final raw = all[key];
      if (raw == null || raw.isEmpty) continue;
      try {
        for (final item in jsonDecode(raw) as List<Object?>) {
          final draft = OfflineDraft.fromJson(item);
          if (draft != null) drafts.putIfAbsent(draft.clientRef, () => draft);
        }
      } catch (_) {
        // 壞掉的一份略過，不擋住其他的。
      }
    }
    return drafts.values.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  /// 讀出某帳本底下的所有草稿；壞掉的項目一律略過，不讓單筆壞資料擋住整個 App。
  static Future<List<OfflineDraft>> load(String userId, String ledgerId) =>
      _locked(() async {
        final all = await _readAll();
        return _read(all, _bucketKeys(all, userId, ledgerId));
      });

  /// 某位使用者所有帳本的草稿，用帳本分開；個人帳本是空字串。
  static Future<Map<String, List<OfflineDraft>>> loadAll(String userId) =>
      _locked(() async {
        final all = await _readAll();
        final prefix = _bucketKey(userId, 'x');
        final start = prefix.substring(0, prefix.length - 1);
        final ledgers = {
          for (final key in all.keys)
            if (key.startsWith(start)) _ledgerOf(key.substring(start.length)),
        };
        return {
          for (final id in ledgers)
            if (_read(all, _bucketKeys(all, userId, id)) case final drafts
                when drafts.isNotEmpty)
              id: drafts,
        };
      });

  static String _ledgerOf(String bucket) =>
      bucket == 'personal' || bucket.startsWith('personal:') ? '' : bucket;

  /// 把 [from] 裡的 [refs] 換成 [change] 之後的樣子，放進 [to]。
  ///
  /// 先存好新的再拿掉舊的。中途 App 被關掉時兩邊都有，不會不見。
  static Future<void> move(
    String userId, {
    required String from,
    required String to,
    required Set<String> refs,
    required OfflineDraft Function(OfflineDraft draft) change,
  }) => _locked(() async {
    final all = await _readAll();
    final source = _bucketKeys(all, userId, from);
    final target = _bucketKeys(all, userId, to);
    final before = _read(all, source);
    final moved = [
      for (final draft in before)
        if (refs.contains(draft.clientRef)) change(draft),
    ];
    if (moved.isEmpty) return;
    final next = [..._read(all, target), ...moved];
    target.forEach(all.remove);
    all[target.first] = jsonEncode([for (final d in next) d.toJson()]);
    await _writeAll(all);
    final kept = before.where((d) => !refs.contains(d.clientRef)).toList();
    source.forEach(all.remove);
    if (kept.isNotEmpty) {
      all[source.first] = jsonEncode([for (final d in kept) d.toJson()]);
    }
    await _writeAll(all);
  });

  static String _namesKey(String userId) => '$_namesPrefix$userId';

  /// 帳本的名稱。帳本被刪掉以後，伺服器就不會再說它叫什麼。
  static Future<Map<String, String>> readNames(String userId) async {
    final raw = (await _locked(_readAll))[_namesKey(userId)];
    try {
      return (jsonDecode(raw ?? '{}') as Map).cast<String, String>();
    } catch (_) {
      return {};
    }
  }

  static Future<void> rememberNames(
    String userId,
    Map<String, String> names,
  ) async {
    final before = await readNames(userId);
    if (names.entries.every((e) => before[e.key] == e.value)) return;
    await _locked(() async {
      final all = await _readAll();
      all[_namesKey(userId)] = jsonEncode({...before, ...names});
      await _writeAll(all);
    });
  }

  /// 修改某帳本底下的草稿清單。[change] 拿到最新的內容，回傳要留下的。
  static Future<void> update(
    String userId,
    String ledgerId,
    List<OfflineDraft> Function(List<OfflineDraft> drafts) change,
  ) => _locked(() async {
    final all = await _readAll();
    final keys = _bucketKeys(all, userId, ledgerId);
    final next = change(_read(all, keys));
    keys.forEach(all.remove);
    if (next.isNotEmpty) {
      all[keys.first] = jsonEncode([for (final d in next) d.toJson()]);
    }
    await _writeAll(all);
  });

  /// 覆寫某帳本底下的草稿清單。
  static Future<void> save(
    String userId,
    String ledgerId,
    List<OfflineDraft> drafts,
  ) => update(userId, ledgerId, (_) => drafts);

  /// 還不知道使用者是誰時的分檔名稱。同一次登入一直相同，換一次登入就不同。
  static Future<String> sessionOwner(String Function() create) =>
      _locked(() async {
        final all = await _readAll();
        final saved = all[_sessionKey];
        if (saved != null && saved.isNotEmpty) return saved;
        final made = all[_sessionKey] = 'session-${create()}';
        await _writeAll(all);
        return made;
      });

  /// 確認使用者以後，把這次登入還不知道是誰時存的草稿搬過去。
  /// 回傳原本的分檔名稱，沒有時是 null。
  static Future<String?> adoptSession(String userId) => _locked(() async {
    final all = await _readAll();
    final session = all.remove(_sessionKey);
    if (session == null) return null;
    final prefix = '$_keyPrefix$session.';
    for (final key in [...all.keys.where((k) => k.startsWith(prefix))]) {
      final target = '$_keyPrefix$userId.${key.substring(prefix.length)}';
      final merged = _read(all, [target, key]);
      all.remove(key);
      all[target] = jsonEncode([for (final d in merged) d.toJson()]);
    }
    await _writeAll(all);
    return session;
  });

  /// 記住最近一次已驗證登入的使用者，供離線冷啟動還原正確分檔。
  static Future<void> rememberUserId(String userId) async {
    if (userId.isEmpty) return;
    await _locked(() async {
      final all = await _readAll();
      all[_lastUserIdKey] = userId;
      await _writeAll(all);
    });
  }

  static Future<String?> readRememberedUserId() async {
    final userId = (await _locked(_readAll))[_lastUserIdKey];
    return userId == null || userId.isEmpty ? null : userId;
  }

  /// 登出時呼叫：忘記使用者，也結束這次登入的代號，下一個人才看不到。
  static Future<void> clearRememberedUserId() => _locked(() async {
    final all = await _readAll();
    all
      ..remove(_lastUserIdKey)
      ..remove(_sessionKey);
    await _writeAll(all);
  });

  /// 將 App 被系統中止時留下的 sending 狀態恢復為可人工處理。
  /// 已建立交易的草稿標為 failed，避免啟動時再次建立交易；其餘可由使用者重試。
  static Future<void> recoverInterruptedSends(
    String userId,
    String ledgerId,
  ) async {
    final drafts = await load(userId, ledgerId);
    if (drafts.every((d) => d.status != OfflineDraftStatus.sending)) return;
    await update(
      userId,
      ledgerId,
      (drafts) => [
        for (final draft in drafts)
          draft.status != OfflineDraftStatus.sending
              ? draft
              : draft.copyWith(
                  status: draft.postedTransactionId == null
                      ? OfflineDraftStatus.pending
                      : OfflineDraftStatus.failed,
                  // 舊版沒有記下送了什麼。那時送的就是現在的內容。
                  sentPayload: draft.sentPayload ?? draft.payload,
                ),
      ],
    );
  }

  /// 移除單一草稿（入帳成功或使用者捨棄後呼叫）。
  static Future<void> remove(
    String userId,
    String ledgerId,
    String clientRef,
  ) => update(
    userId,
    ledgerId,
    (drafts) => drafts.where((d) => d.clientRef != clientRef).toList(),
  );

  /// 清除某位使用者的所有草稿與照片副本（帳號刪除成功後呼叫）。
  static Future<void> clearUser(String userId) async =>
      deletePhotos(await _locked(() => _clearUser(userId)));

  static Future<List<String>> _clearUser(String userId) async {
    final all = await _readAll();
    final prefix = '$_keyPrefix${userId.isEmpty ? 'anon' : userId}.';
    final photoPaths = <String>[];
    for (final entry in all.entries.where(
      (entry) => entry.key.startsWith(prefix),
    )) {
      try {
        final decoded = jsonDecode(entry.value);
        if (decoded is! List) continue;
        for (final item in decoded) {
          final draft = OfflineDraft.fromJson(item);
          if (draft != null) photoPaths.addAll(draft.photoPaths);
        }
      } catch (_) {}
    }
    all.removeWhere((key, _) => key.startsWith(prefix));
    all.remove(_namesKey(userId));
    if (all[_lastUserIdKey] == userId) all.remove(_lastUserIdKey);
    await _writeAll(all);
    return photoPaths;
  }

  /// 測試用：覆寫照片副本的存放資料夾。
  @visibleForTesting
  static Directory? overridePhotosDirectory;

  /// 把草稿的照片附件保存到 App 私有目錄。
  ///
  /// 計畫書 5.5 決定離線草稿「僅文字」：照片不會被靜默丟失，但也不假裝已保存。
  /// 這裡把使用者已選的照片保存一份到 App 私有目錄，讓草稿在 App 關閉／重啟後
  /// 仍可看到「有 1 張照片待補上傳」，並在使用者確認送出後再上傳。
  ///
  /// iOS 上照片經 [OfflinePhotoVault] 以 AES-256-GCM 加密後才落地；
  /// 加密失敗的照片不會被保存，也不會留下明文。
  static Future<List<String>> persistPhotos(List<String> sourcePaths) async {
    if (sourcePaths.isEmpty) return const [];
    try {
      final target =
          overridePhotosDirectory ??
          Directory(
            '${(await getApplicationSupportDirectory()).path}/offline_drafts_photos',
          );
      if (!target.existsSync()) await target.create(recursive: true);
      final saved = <String>[];
      for (final src in sourcePaths) {
        final path = await OfflinePhotoVault.encryptCopy(src, target);
        if (path != null) saved.add(path);
      }
      return saved;
    } catch (_) {
      return const [];
    }
  }

  /// 刪除草稿的本地照片副本（入帳成功或捨棄後呼叫，避免累積無主檔案）。
  static Future<void> deletePhotos(List<String> paths) async {
    for (final path in paths) {
      try {
        final file = File(path);
        if (file.existsSync()) await file.delete();
      } catch (_) {
        // 刪除失敗不影響主流程。
      }
    }
  }
}
