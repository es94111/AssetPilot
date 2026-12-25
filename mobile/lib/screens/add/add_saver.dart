import 'dart:convert';
import 'dart:math';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../../offline/connectivity_service.dart';
import '../../offline/form_draft_store.dart';
import '../../offline/offline_draft_core.dart';
import '../../offline/offline_draft_service.dart';
import '../../platform/notification_capture.dart';
import 'add_form.dart';
import 'plain_error.dart';
import 'save_result.dart';

export 'save_result.dart';

/// 上次送出、還不知道有沒有記好的內容。
class _Attempt {
  const _Attempt(this.transfer, this.ref, this.body);

  /// 用同一個識別碼送過不只一種內容，不知道帳上是哪一種。
  /// 內容是空的，所以和任何內容都不相同，一定要連線確認過才算數。
  const _Attempt.unknown(this.ref) : transfer = false, body = const {};

  final bool transfer;
  final String ref;
  final Map<String, dynamic> body;

  static _Attempt? fromJson(Object? json) => json is Map<String, dynamic>
      ? _Attempt(
          json['transfer'] == true,
          '${json['ref']}',
          (json['body'] as Map).cast<String, dynamic>(),
        )
      : null;

  Map<String, dynamic> toJson() => {
    'transfer': transfer,
    'ref': ref,
    'body': body,
  };

  bool same(bool transfer, Map<String, dynamic> body) =>
      transfer == this.transfer && jsonEncode(body) == jsonEncode(this.body);
}

/// 把 [AddForm] 送出去。所有「不能記成兩筆」的規則都在這裡。
class AddSaver {
  AddSaver(this.form);

  final AddForm form;

  /// 這一筆的識別碼。伺服器可能已經記好、只是沒有回應，之後重按存好、改存草稿、
  /// 或關掉再接續，都用同一個，才不會記成兩筆。
  /// 收支與轉帳各用一個，伺服器不接受同一個識別碼換種類。
  String transactionRef = _newRef();
  String transferRef = _newRef();
  _Attempt? _attempt;

  static String _newRef() => newClientRef(Random.secure());

  ApiClient get _api => ApiClient.instance;

  /// 連續記帳的下一筆要用新的識別碼。
  void _renew() {
    transactionRef = _newRef();
    transferRef = _newRef();
    _attempt = null;
  }

  Map<String, dynamic> toJson() => {
    ...form.toJson(),
    'transactionRef': transactionRef,
    'transferRef': transferRef,
    'attempt': _attempt?.toJson(),
  };

  /// 接續上次沒存的內容，識別碼也接續。
  void restore(Map<String, dynamic> json) {
    form.restore(json);
    transactionRef = '${json['transactionRef']}';
    transferRef = '${json['transferRef']}';
    _attempt = _Attempt.fromJson(json['attempt']);
  }

  /// 內容存在原本的使用者與帳本底下，中途換了也一樣。
  Future<void> keep() async {
    final draft = toJson();
    final owner = await form.pin.ownerSoon();
    if (owner == null) return;
    await FormDraftStore.save(owner, form.pin.ledgerId, draft);
  }

  Future<void> forget() async {
    final owner = await form.pin.ownerSoon();
    if (owner != null) await FormDraftStore.clear(owner, form.pin.ledgerId);
  }

  /// 送出。呼叫前要先通過 [AddForm.check]。
  Future<SaveResult> save() => form.pin.run(_save);

  Future<SaveResult> _save() async {
    // 離線草稿不經過 API 的統一唯讀防線，所以在這裡先擋。
    if (form.pin.readOnly) {
      return SaveFailed(trKey('ledgerReadOnlyNotice'));
    }
    final body = form.body();
    try {
      return switch (form.mode) {
        AddMode.edit => await _update(body),
        AddMode.notification => await _confirm(form.notification!, body),
        AddMode.create => await _create(body),
      };
    } catch (error) {
      return SaveFailed(plainError(error));
    }
  }

  // ── 新增 ───────────────────────────────────────────────────

  Future<SaveResult> _create(Map<String, dynamic> body) async {
    final transfer = form.isTransfer;
    final ref = transfer ? transferRef : transactionRef;
    final earlier = _attempt;
    // 上次可能已經記好，而且內容改過：一定要連上伺服器才分得清楚，不能放進草稿。
    final changed = earlier != null && !earlier.same(transfer, body);
    final unsure = SaveFailed(trKey('uiAddUnsure'), calm: true);
    if (!ConnectivityService.instance.online) {
      return changed ? unsure : await _saveDraft(body, ref, transfer);
    }
    if (changed && (earlier.transfer || transfer)) {
      // 轉帳沒有「用新內容更新」，所以先把上次那一筆拿掉再重記。
      if (!await _removeEarlier(earlier)) return unsure;
      return _create(body);
    }

    _attempt = changed ? _Attempt.unknown(ref) : _Attempt(transfer, ref, body);
    // 送出途中 App 被關掉時，下次接續才知道這筆可能已經記好。
    await keep();
    String? postedId;
    final notices = <String>[];
    final Map<String, dynamic> reply;
    try {
      if (transfer) {
        reply = await _api.transfer({...body, 'clientRef': ref});
      } else {
        reply = await _createOrUpdate(body, ref);
        final id = '${reply['id'] ?? ''}';
        postedId = id.isEmpty ? null : id;
        if (form.photos.isNotEmpty && id.isNotEmpty) {
          try {
            await _api.uploadTransactionPhotos(id, form.photos);
          } on ApiException catch (error) {
            if (isRetryableStatus(error.statusCode)) rethrow;
            // 交易已經記好，只有照片不被接受。留在表單會讓人以為沒存到。
            notices.add(
              trKey('uiAddPhotosRejected', {'reason': plainError(error)}),
            );
          }
        }
      }
    } on _UpdateLater {
      _attempt = _Attempt.unknown(ref);
      await keep();
      return unsure;
    } on ApiException catch (error) {
      // 連線問題改成草稿；內容或權限的錯誤直接顯示，並回到送出以前的狀態。
      if (!isRetryableStatus(error.statusCode)) {
        _attempt = earlier;
        rethrow;
      }
      if (changed && postedId == null) return unsure;
      return await _saveDraft(body, ref, transfer, postedId: postedId);
    }
    final record = _record(body, reply);
    _renew();
    await forget();
    return SavePosted(record, notices: notices);
  }

  /// 新增一筆收支。伺服器認得 [ref]、沒有再新增時，表示上一次其實已經記好，
  /// 改用這次的內容更新，否則使用者後來改的金額會不見。
  Future<Map<String, dynamic>> _createOrUpdate(
    Map<String, dynamic> body,
    String ref,
  ) async {
    final created = await _api.createTransaction({...body, 'clientRef': ref});
    final id = '${created['id'] ?? ''}';
    if (created['inserted'] != false || id.isEmpty) return created;
    try {
      await _api.updateTransaction(id, body);
    } on ApiException catch (error) {
      if (isRetryableStatus(error.statusCode)) throw const _UpdateLater();
      rethrow;
    }
    // 回應裡的台幣是上次的內容。
    return {'id': id, 'inserted': false};
  }

  /// 找出上次那一筆並刪掉。用同一個識別碼重送，沒記過的會先記起來，所以一定找得到。
  Future<bool> _removeEarlier(_Attempt earlier) async {
    try {
      final body = {...earlier.body, 'clientRef': earlier.ref};
      final String id;
      if (earlier.transfer) {
        id = _transferId(await _api.transfer(body));
      } else {
        id = '${(await _api.createTransaction(body))['id'] ?? ''}';
      }
      if (id.isEmpty) return false;
      try {
        await _api.deleteTransaction(id);
      } on ApiException catch (error) {
        if (error.statusCode != 404) rethrow;
      }
    } on ApiException catch (error) {
      if (isRetryableStatus(error.statusCode)) return false;
      if (error.statusCode == 401 || error.statusCode == 403) rethrow;
      // 內容不被接受，代表上次也沒有記到。
    }
    _renew();
    await keep();
    return true;
  }

  static String _transferId(Map<String, dynamic> reply) =>
      reply['transferOut'] is Map
      ? '${(reply['transferOut'] as Map)['id'] ?? ''}'
      : '';

  /// 存成離線草稿。[postedId] 有值時交易已經入帳，草稿只用來補傳照片。
  ///
  /// 草稿沿用同一個識別碼，之後送出不會重複入帳。照片會複製到 App 自己的資料夾。
  Future<SaveResult> _saveDraft(
    Map<String, dynamic> body,
    String ref,
    bool transfer, {
    String? postedId,
  }) async {
    final service = OfflineDraftService.instance;
    final draft = await service.save(
      payload: body,
      clientRef: ref,
      postedTransactionId: postedId,
      sentPayload: postedId == null ? _attempt?.body : body,
      kind: transfer ? OfflineDraftKind.transfer : OfflineDraftKind.transaction,
      photoPaths: transfer ? const [] : [...form.photos],
      place: (owner: await form.pin.owner(), ledgerId: form.pin.ledgerId),
    );
    // 交易已經入帳，照片又存不下來（例如空間不足）：草稿沒有東西可以補傳。
    final nothingLeft = postedId != null && draft.photoPaths.isEmpty;
    if (nothingLeft) await service.discard(draft);
    _renew();
    await forget();
    final hint = trKey(switch ((postedId, nothingLeft)) {
      (null, _) => 'offlineDraftsSavedHint',
      (_, true) => 'offlineDraftsPostedNoPhotoHint',
      _ => 'offlineDraftsPostedPhotoHint',
    });
    final elsewhere = form.pin.current ? '' : '\n${trKey('uiAddOtherLedger')}';
    return SaveDrafted('$hint$elsewhere', warn: nothingLeft);
  }

  PostedRecord _record(Map<String, dynamic> body, Map<String, dynamic> reply) {
    final twd = reply['twdAmount'];
    final fee = reply['fxFee'];
    final amount = body['amount'] as num;
    return PostedRecord(
      id: form.isTransfer ? _transferId(reply) : '${reply['id'] ?? ''}',
      ledgerId: form.pin.ledgerId,
      type: form.type,
      title: form.title,
      amount: amount,
      currency: form.currency,
      date: '${body['date']}',
      counted: !form.isTransfer && !form.excludeFromStats,
      twd: twd is num
          ? twd + (fee is num ? fee : 0)
          : form.currency == 'TWD'
          ? amount
          : null,
    );
  }

  // ── 編輯 ───────────────────────────────────────────────────

  /// 修改既有的交易。離線草稿只給新增用，所以斷線時留在畫面上。
  Future<SaveResult> _update(Map<String, dynamic> body) async {
    final id = form.existing!.id;
    try {
      await _api.updateTransaction(id, body);
    } on ApiException catch (error) {
      final gone = SaveFailed(trKey('uiAddEditGone'));
      if (error.statusCode == 404) return gone;
      if (error.statusCode != 409) rethrow;
      final latest = await _latest();
      if (latest == null) return gone;
      // 停用的信用卡也是 409，版本沒有變就照原本的說明。
      if (latest.updatedAt == form.version) rethrow;
      // 上次其實有存到、只是沒收到回應時，內容會一模一樣。
      if (!_sameContent(latest, body)) return SaveConflict(latest);
    }
    final notices = <String>[];
    if (form.photos.isNotEmpty) {
      try {
        await _api.uploadTransactionPhotos(id, form.photos);
      } on ApiException catch (error) {
        notices.add(
          trKey('uiAddPhotosRejected', {'reason': plainError(error)}),
        );
      }
    }
    return SavePosted(_record(body, {'id': id}), notices: notices);
  }

  /// 伺服器上現在的內容。手續費另存成一筆，一起讀回來。
  /// 已經被刪掉時是 null。
  Future<Txn?> _latest() async {
    final Map<String, dynamic> json;
    try {
      json = await _api.transactionDetail(form.existing!.id);
    } on ApiException catch (error) {
      if (error.statusCode == 404) return null;
      rethrow;
    }
    final latest = form.existing!.withDetail(json);
    if (latest.linkedId.isEmpty || latest.type != 'expense') return latest;
    final fee = Txn.fromJson(await _api.transactionDetail(latest.linkedId));
    return fee.isFxFee
        ? form.existing!.withDetail({...json, 'fxFee': fee.amount})
        : latest;
  }

  static bool _sameContent(Txn latest, Map<String, dynamic> body) {
    final tags = body['tagIds'] as List?;
    final rate = body['fxRate'] as num?;
    return latest.type == body['type'] &&
        latest.originalAmount == body['amount'] &&
        latest.currency == body['currency'] &&
        latest.date == body['date'] &&
        latest.categoryId == (body['categoryId'] ?? '') &&
        latest.accountId == (body['accountId'] ?? '') &&
        latest.note == body['note'] &&
        latest.excludeFromStats == body['excludeFromStats'] &&
        (rate == null || num.tryParse(latest.fxRate) == rate) &&
        (tags == null ||
            tags.length == latest.tags.length &&
                latest.tags.every((tag) => tags.contains(tag.id)));
  }

  Future<void> delete() =>
      form.pin.run(() => _api.deleteTransaction(form.existing!.id));

  // ── 通知草稿 ────────────────────────────────────────────────

  /// 使用者確認後才入帳。用草稿的識別碼，重按不會變兩筆。
  Future<SaveResult> _confirm(
    NotificationDraft draft,
    Map<String, dynamic> body,
  ) async {
    await saveEdits();
    if (!_api.isLoggedIn ||
        !_api.isPersonalLedgerFor(draft.ownerId) ||
        NotificationCapturePlatform.snapshot.value.ownerId != draft.ownerId) {
      return SaveFailed(trKey('notificationCapturePersonalLedger'));
    }
    final later = SaveFailed(
      trKey('notificationCaptureConfirmLater'),
      calm: true,
    );
    if (!ConnectivityService.instance.online) return later;
    final Map<String, dynamic> reply;
    try {
      reply = await _createOrUpdate(body, draft.id);
    } on _UpdateLater {
      return later;
    } on ApiException catch (error) {
      if (isRetryableStatus(error.statusCode)) return later;
      rethrow;
    }
    final id = '${reply['id'] ?? ''}';
    if (id.isEmpty) return later;

    // 入帳與照片是兩件事。帳本確認後就移除草稿，照片失敗也一樣。
    final notices = <String>[];
    try {
      await NotificationCapturePlatform.discard(draft);
    } catch (_) {
      notices.add(trKey('notificationCapturePostedCleanup'));
    }
    if (form.photos.isNotEmpty) {
      // 途中登出或換了帳本，照片不能傳到別人的帳上。
      if (_api.isLoggedIn && _api.isPersonalLedgerFor(draft.ownerId)) {
        try {
          await _api.uploadTransactionPhotos(id, form.photos);
        } catch (error) {
          notices.add(
            trKey('uiAddPhotosRejected', {'reason': plainError(error)}),
          );
        }
      } else {
        notices.add(trKey('featuresTransactionsMessagesPhotoUploadFailed'));
      }
    }
    return SavePosted(_record(body, reply), notices: notices);
  }

  /// 把改過的內容存回通知草稿，不入帳。
  Future<void> saveEdits() async {
    final draft = form.notification!;
    if (!_api.isLoggedIn || !_api.isPersonalLedgerFor(draft.ownerId)) {
      throw AddRefusal(trKey('notificationCapturePersonalLedger'));
    }
    final amount = form.result;
    final saved = await NotificationCapturePlatform.saveEdits(draft, {
      'amount': amount.ok ? amount.text : '',
      'currency': form.currency,
      'note': form.note.trim(),
      if (form.pickedDate != null) 'date': LedgerDate.ymd(form.date),
      if (form.accountId != null) 'accountId': form.accountId,
      if (form.categoryId != null) 'categoryId': form.categoryId,
      'fxRate': form.fxRate,
      'fxFee': form.fxFee,
      'excludeFromStats': form.excludeFromStats,
    });
    if (!saved) throw AddRefusal(trKey('notificationCaptureStorageError'));
  }

  // ── 復原與小工具 ────────────────────────────────────────────

  /// 刪掉剛記的那一筆。只有伺服器說刪掉了才算數。
  static Future<UndoResult> undo(PostedRecord record) async {
    final api = ApiClient.instance;
    // 換了帳本之後再復原，會對到別本帳。
    if (!isSameLedger(api.activeLedgerId, record.ledgerId)) {
      return UndoResult.otherLedger;
    }
    try {
      await api.deleteTransaction(record.id);
      return UndoResult.done;
    } on ApiException catch (error) {
      return error.statusCode == 404 ? UndoResult.gone : UndoResult.failed;
    } catch (_) {
      return UndoResult.failed;
    }
  }
}

/// 上次那筆已經記好，但這次的內容沒有更新成功。
class _UpdateLater implements Exception {
  const _UpdateLater();
}
