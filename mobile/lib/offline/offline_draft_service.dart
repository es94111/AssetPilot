import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../ledger_changes.dart';
import '../platform/offline_photo_vault.dart';
import 'form_draft_store.dart';
import 'offline_draft_api.dart';
import 'offline_draft_core.dart';
import 'offline_draft_store.dart';

export 'offline_draft_api.dart'
    hide ServerDraftApi, ServerSendContext, mergeSent, resendTransfer;

/// 離線草稿的協調層：保存、確認送出、失敗處理與狀態通知。
///
/// 與後端的關係：
/// - 送出時一律帶 `clientRef`，後端以 `(user_id, client_ref)` 唯一鍵去重，
///   因此逾時或結果不明時可以用同一識別重試，不會重複入帳。
/// - 只有後端回應成功後才移除本地草稿；失敗時保留草稿並標記原因，
///   讓使用者可以重試、修改或捨棄。
class OfflineDraftService {
  OfflineDraftService._() {
    // 監聽登入狀態：登出（或 session 過期）的當下就停止自動重試並解除綁定，
    // 下一個人登入、使用者資料還讀不到時，才不會看到上一個人的草稿。
    // 草稿本身**不會**被刪除——它依「使用者 + 帳本」分檔保存，
    // 同一帳號下次登入仍可找回（計畫書 5.5）。
    ApiClient.instance.authState.addListener(() {
      if (!ApiClient.instance.isLoggedIn) _unbind();
    });
    ApiClient.instance.knownLedgers.addListener(() => _learnLedgers());
  }

  static final OfflineDraftService instance = OfflineDraftService._();

  @visibleForTesting
  static OfflineDraftApi? overrideApi;

  /// 這個人還沒處理完的草稿有幾筆，包含其他帳本的。
  final ValueNotifier<int> pendingCount = ValueNotifier<int>(0);

  /// 草稿或帳本的狀態變了就加一。換帳本時筆數可能一樣，所以畫面要聽這個。
  final ValueNotifier<int> changes = ValueNotifier<int>(0);

  Timer? _retryTimer;

  String _userId = '';
  String _ledgerId = '';

  String get userId => _userId;
  String get ledgerId => _ledgerId;

  /// 還不知道使用者時用的分檔，後來確認是誰。
  final Map<String, String> _known = {};

  void _unbind() {
    pause();
    _userId = '';
    _ledgerId = '';
    pendingCount.value = 0;
    changes.value++;
  }

  /// 記住帳本的名稱，之後帳本不在了還說得出是哪一本。
  Future<void> _learnLedgers() async {
    final known = ApiClient.instance.knownLedgers.value;
    if (known == null) return;
    if (_userId.isNotEmpty) {
      try {
        await OfflineDraftStore.rememberNames(_userId, {
          for (final MapEntry(key: id, value: ledger) in known.entries)
            if (!isPersonalLedgerId(id) && ledger.name.isNotEmpty)
              id: ledger.name,
        });
      } catch (_) {
        // 名稱沒記到只是少寫幾個字，不影響草稿。
      }
    }
    changes.value++;
  }

  /// 現在存草稿要放在誰的分檔。還沒問到使用者時，先用這次登入以來記住的那位；
  /// 都不知道就用這次登入的代號，[bind] 確認之後會搬過去。
  Future<String> ownerKey() async {
    if (_userId.isNotEmpty) return _userId;
    final remembered = await OfflineDraftStore.readRememberedUserId();
    return remembered ??
        await OfflineDraftStore.sessionOwner(() => newClientRef(_random));
  }

  /// 之前拿到的分檔現在是誰的。
  String resolveOwner(String owner) => _known[owner] ?? owner;

  /// 綁定目前使用者與帳本。切換時先停止自動重試，避免把前一帳本的草稿
  /// 在新帳號下送出。
  Future<void> bind({required String userId, required String ledgerId}) async {
    if (_userId == userId && _ledgerId == ledgerId) return;
    _userId = userId;
    _ledgerId = ledgerId;
    _retryTimer?.cancel();
    _retryTimer = null;
    if (userId.isNotEmpty) {
      final session = await OfflineDraftStore.adoptSession(userId);
      if (session != null) {
        _known[session] = userId;
        await FormDraftStore.adopt(session, userId);
      }
      await OfflineDraftStore.recoverInterruptedSends(userId, ledgerId);
    }
    await OfflineDraftStore.rememberUserId(userId);
    await _learnLedgers();
    await refreshCount();
  }

  /// 網路不可用但登入 Cookie 仍在時，還原上次驗證過的使用者分檔。
  Future<bool> restoreRememberedBinding({required String ledgerId}) async {
    if (!ApiClient.instance.isLoggedIn) return false;
    final userId = await OfflineDraftStore.readRememberedUserId();
    if (userId == null) return false;
    await bind(userId: userId, ledgerId: ledgerId);
    return true;
  }

  /// 帳本切換時只換帳本、不換使用者，不需要網路。尚未綁定使用者時略過
  /// （初次綁定會在取得使用者後讀取最新的帳本 id）。
  Future<void> bindLedger(String ledgerId) async {
    if (_userId.isEmpty) return;
    await bind(userId: _userId, ledgerId: ledgerId);
  }

  /// 讀出目前帳本底下的草稿。
  Future<List<OfflineDraft>> list() async {
    final ledgerId = _ledgerId;
    return OfflineDraftStore.load(await ownerKey(), ledgerId);
  }

  /// 更新待處理筆數（供 UI 顯示徽章）。
  Future<void> refreshCount() async {
    final all = await OfflineDraftStore.loadAll(await ownerKey());
    pendingCount.value = all.values
        .expand((drafts) => drafts)
        .where(isOutstanding)
        .length;
    changes.value++;
  }

  Future<DraftPlace> _here() async {
    final ledgerId = _ledgerId;
    return (owner: await ownerKey(), ledgerId: ledgerId);
  }

  /// 保存一筆草稿（離線或使用者主動選擇「稍後送出」）。
  ///
  /// 若 [clientRef] 已存在則覆寫該筆（同一草稿的後續編輯），
  /// 否則建立新草稿並附上照片副本。[place] 是這筆草稿屬於誰、哪本帳，
  /// 沒給時是目前的使用者與帳本。
  ///
  /// [sentPayload] 是上次送出、可能已經在帳上的內容，見 [OfflineDraft.sentPayload]。
  Future<OfflineDraft> save({
    required Map<String, dynamic> payload,
    OfflineDraftKind kind = OfflineDraftKind.transaction,
    String? clientRef,
    String? postedTransactionId,
    Map<String, dynamic>? sentPayload,
    List<String> photoPaths = const [],
    DraftPlace? place,
  }) async {
    final (:owner, :ledgerId) = place ?? await _here();
    final ref = clientRef ?? newClientRef(_random);
    final now = DateTime.now();
    final savedPhotos = photoPaths.isEmpty
        ? null
        : await OfflineDraftStore.persistPhotos(photoPaths);
    late final OfflineDraft draft;
    await OfflineDraftStore.update(owner, ledgerId, (drafts) {
      final existing = drafts.where((d) => d.clientRef == ref).firstOrNull;
      draft = OfflineDraft(
        clientRef: ref,
        kind: kind,
        ledgerId: ledgerId,
        payload: payload,
        status: OfflineDraftStatus.pending,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
        attempts: existing?.attempts ?? 0,
        photoPaths: savedPhotos ?? existing?.photoPaths ?? const [],
        postedTransactionId:
            postedTransactionId ?? existing?.postedTransactionId,
        sentPayload: mergeSent(
          existing?.sentPayload,
          sentPayload,
          known: postedTransactionId != null,
        ),
      );
      return [...drafts.where((d) => d.clientRef != ref), draft]
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    });
    await refreshCount();
    return draft;
  }

  /// 送出草稿。成功才移除本地資料。
  ///
  /// 回傳 [DraftSubmitResult]，讓 UI 能區分「已入帳」與「仍待處理」，
  /// 不顯示虛假的成功訊息。
  ///
  /// 自動重試和使用者同時送同一筆時，共用同一次結果。
  Future<DraftSubmitResult> submit(OfflineDraft draft) =>
      _sending[draft.clientRef] ??= _submit(draft).whenComplete(() {
        _sending.remove(draft.clientRef);
      });

  final Map<String, Future<DraftSubmitResult>> _sending = {};

  Future<DraftSubmitResult> _submit(OfflineDraft draft) async {
    final login = ApiClient.instance.loginCount;
    // 送出途中可能換帳本或換人，寫回時要寫到原本的地方。
    final place = await _here();
    final drafts = await OfflineDraftStore.load(place.owner, place.ledgerId);
    final current = drafts
        .where((d) => d.clientRef == draft.clientRef)
        .firstOrNull;
    if (current == null) {
      return const DraftSubmitResult(
        outcome: DraftSubmitOutcome.missing,
        message: '草稿已不存在，可能已被送出或捨棄',
      );
    }

    // 從別本帳移過來的，帳戶與分類選好以前送出去會記錯。
    if (current.needsChoice) {
      return DraftSubmitResult(
        outcome: DraftSubmitOutcome.failed,
        message: trKey('uiAppDraftNeedsChoice'),
      );
    }

    // 送出前重新驗證登入、帳本與權限（計畫書 5.5）。登入與帳本不符屬於
    // App 當下的狀態而非草稿本身的問題，因此不改動草稿；唯讀則寫入失敗原因，
    // 讓使用者在清單上看得到為何無法送出。
    // 從確認權限到補傳照片，都固定在草稿自己的帳本。途中換了帳本也不會送到別本。
    return ApiClient.instance.inLedger(
      current.ledgerId,
      () => _send(place, current, login),
    );
  }

  Future<DraftSubmitResult> _send(
    DraftPlace place,
    OfflineDraft current,
    int login,
  ) async {
    final gate = await checkDraftSendGate(
      current.ledgerId,
      overrideSendContext ?? ServerSendContext(current.ledgerId),
    );
    // 確認權限時登出又換人登入，不能用新的人送出。
    if (login != ApiClient.instance.loginCount) return _notLoggedInResult;
    switch (gate) {
      case DraftSendGate.notLoggedIn:
        return _notLoggedInResult;
      case DraftSendGate.otherLedger:
        return _otherLedgerResult;
      case DraftSendGate.readOnly:
        return _handleFailure(
          place,
          current,
          403,
          trKey('ledgerReadOnlyNotice'),
        );
      case DraftSendGate.ok:
        break;
    }

    final api = overrideApi ?? const ServerDraftApi();
    // 沒收到回應時，帳上可能是這次的內容，也可能是上次的，先記下來再送。
    var inProgress = current.copyWith(
      status: OfflineDraftStatus.sending,
      sentPayload: mergeSent(current.sentPayload, current.payload),
    );
    await _persist(place, inProgress);

    final body = buildSubmitBody(inProgress);
    try {
      if (inProgress.kind == OfflineDraftKind.transfer) {
        await resendTransfer(api, current, body);
      } else {
        var transactionId = inProgress.postedTransactionId;
        if (transactionId != null && transactionId.isNotEmpty) {
          if (current.changedSinceSent) {
            await api.updateTransaction(transactionId, current.payload);
            inProgress = inProgress.copyWith(sentPayload: current.payload);
            await _persist(place, inProgress);
          }
        } else {
          final created = await api.createTransaction(body);
          transactionId = '${created['id'] ?? ''}';
          // 上次其實已經記好，帳上是那時的內容。內容沒改過就不用動，
          // 使用者可能已經在別的裝置改過那一筆。
          if (created['inserted'] == false &&
              transactionId.isNotEmpty &&
              (current.sentPayload == null || current.changedSinceSent)) {
            await api.updateTransaction(transactionId, current.payload);
          }
          if (transactionId.isEmpty && inProgress.photoPaths.isNotEmpty) {
            throw StateError('Transaction response did not include an ID');
          }
          if (inProgress.photoPaths.isNotEmpty) {
            // 先保存已建立的交易 ID；重啟或照片失敗後只重試附件，不重複記帳。
            inProgress = inProgress.copyWith(
              status: OfflineDraftStatus.sending,
              postedTransactionId: transactionId,
              sentPayload: current.payload,
            );
            await _persist(place, inProgress);
          }
        }
        if (inProgress.photoPaths.isNotEmpty) {
          if (transactionId.isEmpty) {
            return await _handlePhotoUploadFailure(place, inProgress);
          }
          DecryptedPhotos? photos;
          try {
            photos = await OfflinePhotoVault.decryptToTemp(
              inProgress.photoPaths,
            );
            await api.uploadTransactionPhotos(transactionId, photos.paths);
          } catch (_) {
            return await _handlePhotoUploadFailure(place, inProgress);
          } finally {
            await photos?.cleanup();
          }
        }
      }
      await OfflineDraftStore.remove(
        place.owner,
        place.ledgerId,
        inProgress.clientRef,
      );
      await OfflineDraftStore.deletePhotos(inProgress.photoPaths);
      await refreshCount();
      // 背景重送成功時沒有畫面在等，要請首頁與清單重新讀取。
      ledgerChanges.value++;
      return const DraftSubmitResult(
        outcome: DraftSubmitOutcome.synced,
        message: '已入帳',
      );
    } on ApiException catch (e) {
      // 確定沒有收下這次的內容時，帳上可能有的還是上次那些。
      return await _handleFailure(
        place,
        isRetryableStatus(e.statusCode) ? inProgress : current,
        e.statusCode,
        e.message,
      );
    } catch (e) {
      return await _handleFailure(place, inProgress, 0, '$e');
    }
  }

  Future<DraftSubmitResult> _handlePhotoUploadFailure(
    DraftPlace place,
    OfflineDraft draft,
  ) async {
    final message =
        '${trKey('offlineDraftsSynced')} · '
        '${trKey('offlineDraftsPhotoPending', {'count': draft.photoPaths.length})}';
    final failed = draft.copyWith(
      status: OfflineDraftStatus.failed,
      attempts: draft.attempts + 1,
      lastError: message,
    );
    await _persist(place, failed);
    await refreshCount();
    ledgerChanges.value++; // 交易已經入帳，只差照片
    return DraftSubmitResult(
      outcome: DraftSubmitOutcome.postedPhotoPending,
      message: message,
      pendingPhotoCount: draft.photoPaths.length,
    );
  }

  Future<DraftSubmitResult> _handleFailure(
    DraftPlace place,
    OfflineDraft draft,
    int statusCode,
    String message,
  ) async {
    final attempts = draft.attempts + 1;
    final retryable = isRetryableStatus(statusCode);
    // 自動重試次數用完，或遇到不可重試的 4xx：標為 failed 交由使用者決定。
    final exhausted = attempts >= maxAutoAttempts;
    final status = (!retryable || exhausted)
        ? OfflineDraftStatus.failed
        : OfflineDraftStatus.pending;
    await _persist(
      place,
      draft.copyWith(status: status, attempts: attempts, lastError: message),
    );
    await refreshCount();
    if (status == OfflineDraftStatus.pending) {
      _scheduleRetry(draft.clientRef, attempts);
    }
    return DraftSubmitResult(
      outcome: status == OfflineDraftStatus.failed
          ? DraftSubmitOutcome.failed
          : DraftSubmitOutcome.retryLater,
      message: message,
      retryable: retryable,
    );
  }

  Future<void> _persist(DraftPlace place, OfflineDraft draft) =>
      OfflineDraftStore.update(
        place.owner,
        place.ledgerId,
        (drafts) => [
          for (final d in drafts) d.clientRef == draft.clientRef ? draft : d,
        ],
      );

  /// 指數退避後自動重試一次；使用者尚未確認前不改變「已入帳」語意。
  void _scheduleRetry(String clientRef, int attempts) {
    _retryTimer?.cancel();
    _retryTimer = Timer(
      Duration(milliseconds: retryDelayMs(attempts)),
      () async {
        final drafts = await list();
        final draft = drafts.where((d) => d.clientRef == clientRef).firstOrNull;
        if (draft == null) return;
        if (draft.status != OfflineDraftStatus.pending) return;
        await submit(draft);
      },
    );
  }

  /// 捨棄草稿（使用者明確放棄）。已入帳的草稿不應出現在這裡。
  Future<void> discard(OfflineDraft draft) => discardAll([draft]);

  Future<void> discardAll(List<OfflineDraft> drafts) async {
    final owner = await ownerKey();
    for (final draft in drafts) {
      await OfflineDraftStore.remove(owner, draft.ledgerId, draft.clientRef);
      await OfflineDraftStore.deletePhotos(draft.photoPaths);
    }
    await refreshCount();
  }

  /// 送出所有等待確認的草稿。
  ///
  /// **恢復連線時只呼叫這裡的「提示」而非直接入帳**：本方法供使用者
  /// 明確按下「全部送出」時使用；App 啟動或網路恢復時只更新狀態。
  Future<List<DraftSubmitResult>> submitAll() async {
    final drafts = await list();
    final results = <DraftSubmitResult>[];
    for (final draft in drafts) {
      if (!isAwaitingConfirmation(draft) &&
          draft.status != OfflineDraftStatus.failed) {
        continue;
      }
      results.add(await submit(draft));
    }
    return results;
  }

  /// 登出時停止自動重試，避免在未登入狀態下送出草稿。
  void pause() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  static final Random _random = Random.secure();

  @visibleForTesting
  static DraftSendContext? overrideSendContext;

  static const DraftSubmitResult _notLoggedInResult = DraftSubmitResult(
    outcome: DraftSubmitOutcome.failed,
    message: '尚未登入，請先登入後再送出草稿',
  );

  static const DraftSubmitResult _otherLedgerResult = DraftSubmitResult(
    outcome: DraftSubmitOutcome.failed,
    message: '草稿屬於其他帳本，請切換回該帳本後再送出',
  );
}
