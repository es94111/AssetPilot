import 'dart:convert';
import 'dart:math';

import '../../api_client.dart';
import '../../offline/offline_draft_core.dart' show newClientRef;
import '../plan/plan_save.dart' show planUncertain;

/// 把發票記成一筆支出，並保證不會因為沒收到回應而記成兩筆。
///
/// 同一張發票在 App 開著的期間都用同一個識別碼。沒收到回應時帳上可能已經有了，
/// 關掉再打開來存，伺服器才認得是同一筆。
class RecordSender {
  RecordSender._();

  factory RecordSender.of(String invoiceId) =>
      _kept.putIfAbsent(invoiceId, RecordSender._);

  static final _kept = <String, RecordSender>{};

  /// 那一筆已經復原（刪掉）了，再記就是新的一筆。
  static void forget(String invoiceId) => _kept.remove(invoiceId);

  final _ref = newClientRef(Random.secure());

  /// 送出後不知道結果的內容，伺服器可能已經記好。
  Map<String, dynamic>? _unsure;
  bool get unsure => _unsure != null;

  /// 那一筆後來可能又被改成別的內容，就算和 [_unsure] 相同也要再更新一次。
  bool _changed = false;

  ApiClient get _api => ApiClient.instance;

  /// 回傳記好的那一筆的識別碼。
  Future<String> create(Map<String, dynamic> body) async {
    final unsure = _unsure;
    if (unsure != null &&
        (_changed || jsonEncode(unsure) != jsonEncode(body))) {
      if (await _settle(unsure, body) case final id?) return id;
    }
    final Map<String, dynamic> reply;
    try {
      reply = await _post(body);
    } catch (error) {
      if (_refused(error)) {
        _unsure = null;
      } else if (planUncertain(error)) {
        _unsure = body;
      }
      rethrow;
    }
    final id = reply['id'] as String;
    if (reply['inserted'] != false) return id;
    _unsure = body;
    // 伺服器說早就有這一筆：讀帳上的內容核對，和這次的不同就改成這次的。
    final booked = await _api.transactionDetail(id);
    if (!_same(booked, body)) {
      _changed = true;
      await _api.updateTransaction(id, {
        ...body,
        'expectedUpdatedAt': booked['updatedAt'],
      });
    }
    return id;
  }

  /// 弄清楚上次那一筆有沒有記好，有就改成新的內容。沒有記下來時回傳 null。
  Future<String?> _settle(
    Map<String, dynamic> unsure,
    Map<String, dynamic> body,
  ) async {
    final String id;
    try {
      id = (await _post(unsure))['id'] as String;
    } catch (error) {
      if (!_refused(error)) rethrow;
      _unsure = null;
      return null;
    }
    _changed = true;
    await _api.updateTransaction(id, body);
    return id;
  }

  Future<Map<String, dynamic>> _post(Map<String, dynamic> body) async {
    final reply = await _api.createTransaction({...body, 'clientRef': _ref});
    if ('${reply['id'] ?? ''}'.isEmpty) {
      throw const FormatException('回應裡沒有這一筆');
    }
    return reply;
  }

  /// 伺服器看過內容後拒絕，確定沒有記下來。登入過期或太頻繁不算，因為還沒看內容。
  static bool _refused(Object error) =>
      error is ApiException &&
      const [400, 404, 409, 413, 422].contains(error.statusCode);

  static bool _same(Map<String, dynamic> booked, Map<String, dynamic> body) {
    String text(Object? value) => value == null ? '' : '$value';
    // 台幣的交易有時沒有原幣金額，或是 0。
    final original = booked['originalAmount'];
    final amount = original is num && original > 0
        ? original
        : booked['amount'];
    return amount is num &&
        (amount - (body['amount'] as num)).abs() < .005 &&
        booked['currency'] == body['currency'] &&
        (booked['tags'] as List? ?? const []).isEmpty &&
        (booked['excludeFromStats'] == true ||
                booked['excludeFromStats'] == 1) ==
            body['excludeFromStats'] &&
        [
          'type',
          'date',
          'categoryId',
          'accountId',
          'note',
        ].every((key) => text(booked[key]) == text(body[key]));
  }
}
