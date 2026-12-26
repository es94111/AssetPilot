import 'dart:convert';
import 'dart:math';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../offline/connectivity_service.dart';
import '../../offline/offline_draft_core.dart' show newClientRef;
import '../add/plain_error.dart';
import '../plan/plan_save.dart' show PlanUnsure, planUncertain;
import 'gap.dart';

/// 補記好的那一筆，[booked] 是帳上的金額。[existed] 是帳上早就有了，這次沒有再記，
/// 內容也沒有動。
typedef AddedMissing = ({String id, bool existed, Booked booked});

/// 把銀行有、帳上沒有的一筆記進帳上，不管重按幾次都只有一筆。
///
/// 識別碼直接用這筆差異的，所以沒收到回應、關掉面板、甚至關掉 App 再來，
/// 伺服器都認得是同一筆。
class MissingSaver {
  MissingSaver._(this._ledgerId, String itemId)
    : _ref = RegExp(r'^[a-f0-9]{32}$').hasMatch(itemId)
          ? itemId
          : newClientRef(Random.secure());

  /// 面板關掉再打開還是同一個，才記得上次送過什麼。
  factory MissingSaver.of(String ledgerId, DiffItem item) =>
      _all['$ledgerId:${item.id}'] ??= MissingSaver._(ledgerId, item.id);

  static final _all = <String, MissingSaver>{};

  final String _ledgerId, _ref;

  /// 送出過、但不知道結果的內容。
  final _sent = <Map<String, dynamic>>[];

  /// 上次沒收到回應，帳上可能已經有了。
  bool get unsure => _sent.isNotEmpty;

  static bool pending(String ledgerId, DiffItem item) =>
      _all['$ledgerId:${item.id}']?.unsure ?? false;

  /// 上次送出的內容，再打開面板時接著用。
  Map<String, dynamic>? get last => _sent.lastOrNull;

  /// 不確定時丟出 [PlanUnsure]，被拒絕時丟出原本的錯誤。
  Future<AddedMissing> save(Map<String, dynamic> body) async {
    if (!unsure && !ConnectivityService.instance.online) {
      throw AddRefusal(trKey('uiReconcileImportOffline'));
    }
    final added = await ApiClient.instance.inLedger(
      _ledgerId,
      () => _save(body),
    );
    _sent.clear();
    return added;
  }

  Future<AddedMissing> _save(Map<String, dynamic> body) async {
    final api = ApiClient.instance;
    final sent = (
      currency: '${body['currency']}',
      amount: body['amount'] as num,
    );
    final (:id, :inserted, :twd) = await _try(body, () async {
      final reply = await api.createTransaction({...body, 'clientRef': _ref});
      final id = reply['id'];
      if (id is! String || id.isEmpty) throw const FormatException('add');
      return (
        id: id,
        inserted: reply['inserted'] != false,
        twd: reply['twdAmount'],
      );
    });
    if (inserted) return (id: id, existed: false, booked: sent);
    // 不是這次打開 App 送的。可能後來又改過，不能蓋掉，也不能讓「復原」刪掉它。
    if (!unsure) {
      return (id: id, existed: true, booked: await _read(id, twd) ?? sent);
    }

    // 上次其實記好了，但伺服器不會說內容一不一樣，要自己核對。
    final Txn booked;
    try {
      booked = Txn.fromJson(await api.transactionDetail(id));
    } catch (_) {
      throw const PlanUnsure();
    }
    final same = _same(booked, body);
    // 送過別的內容時，帳上看起來一樣也要再送，上次的修改可能還在路上。
    if (!same || _sent.any((one) => jsonEncode(one) != jsonEncode(body))) {
      await _try(
        body,
        () => api.updateTransaction(id, {
          ...body,
          'expectedUpdatedAt': booked.updatedAt,
        }),
      );
    }
    return (id: id, existed: false, booked: sent);
  }

  /// 帳上那一筆現在是多少錢。讀不到時用伺服器說的台幣。
  Future<Booked?> _read(String id, Object? twd) async {
    try {
      final tx = Txn.fromJson(await ApiClient.instance.transactionDetail(id));
      final currency = tx.currency.toUpperCase();
      return (
        currency: currency,
        amount: currency == 'TWD' ? tx.amount : tx.originalAmount,
      );
    } catch (_) {
      return twd is num ? (currency: 'TWD', amount: twd) : null;
    }
  }

  /// 送出一次。沒收到可以用的回應時記下內容，下次才知道帳上可能是哪一種。
  Future<T> _try<T>(
    Map<String, dynamic> body,
    Future<T> Function() send,
  ) async {
    try {
      return await send();
    } catch (error) {
      if (!planUncertain(error)) rethrow;
      _sent.add(body);
      throw const PlanUnsure();
    }
  }

  static bool _same(Txn booked, Map<String, dynamic> body) =>
      booked.type == body['type'] &&
      booked.currency.toUpperCase() == body['currency'] &&
      (booked.originalAmount - (body['amount'] as num)).abs() < .005 &&
      (body['fxRate'] == null ||
          num.tryParse(booked.fxRate) == body['fxRate']) &&
      booked.date == body['date'] &&
      booked.categoryId == (body['categoryId'] ?? '') &&
      booked.accountId == (body['accountId'] ?? '') &&
      booked.note == body['note'] &&
      !booked.excludeFromStats &&
      booked.tags.isEmpty;

  /// 把剛補記的那一筆刪掉。只有確定帳上沒有了才回傳 true。
  static Future<bool> undo(String ledgerId, String id) =>
      ApiClient.instance.inLedger(ledgerId, () async {
        final api = ApiClient.instance;
        try {
          await api.deleteTransaction(id);
          return true;
        } on ApiException catch (error) {
          if (error.statusCode == 404) return true;
          if (!planUncertain(error)) return false;
        } catch (_) {
          // 沒收到可以用的回應，下面再確認。
        }
        try {
          await api.transactionDetail(id);
          return false;
        } on ApiException catch (error) {
          return error.statusCode == 404;
        } catch (_) {
          return false;
        }
      });
}
