import 'dart:math';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../../offline/offline_draft_core.dart' show newClientRef;
import '../add/plain_error.dart';
import 'account_saver.dart';
import 'repay_form.dart' show RepayShare;

/// 一次還款要送出的內容。
class RepayOrder {
  const RepayOrder({
    required this.payerId,
    required this.payerName,
    required this.currency,
    required this.date,
    required this.total,
    this.single,
  });

  final String payerId;
  final String payerName;
  final String currency;
  final DateTime date;
  final num total;

  /// 用轉帳只還一張卡時，那張卡與還完的數字；null 是伺服器的信用卡還款。
  final RepayShare? single;

  String get day => LedgerDate.ymd(date);

  bool sameAs(RepayOrder other) =>
      payerId == other.payerId &&
      single?.id == other.single?.id &&
      day == other.day &&
      total == other.total;
}

/// 記好的還款。每張卡還完的餘額只有伺服器直接回應時才有，事後確認到的沒有。
class RepayDone {
  const RepayDone(this.order, this.lines);

  final RepayOrder order;
  final List<RepayLine> lines;
}

class RepayLine {
  const RepayLine({
    required this.name,
    required this.currency,
    required this.amount,
    required this.cardAmount,
    this.balance,
  });

  final String name;
  final String currency;
  final num amount;
  final num cardAmount;
  final num? balance;
}

sealed class RepayOutcome {
  const RepayOutcome();
}

class RepayRecorded extends RepayOutcome {
  const RepayRecorded(this.done);

  final RepayDone done;
}

/// 確定沒有記到，可以再試。
class RepayRefused extends RepayOutcome {
  const RepayRefused(this.message);

  final String message;
}

/// 不知道有沒有記到。確認之前不能再送，才不會變成兩筆。
class RepayUnsure extends RepayOutcome {
  const RepayUnsure();
}

/// 送出還款。
///
/// 每一份內容有自己的識別碼，重送時伺服器認得出是同一次，不會變成兩筆。
/// 舊的伺服器只有轉帳認得它，信用卡還款會略過，所以一起還的時候另外記下當天已有的還款，
/// 沒收到回應時去看有沒有多出一筆一樣的。
class RepaySaver {
  RepaySaver(this.run);

  final T Function<T>(T Function() action) run;

  final _api = ApiClient.instance;
  RepayOrder? _sent;
  Set<String> _before = const {};

  /// 上次沒收到回應、當時也還沒看到的那一筆。伺服器可能晚一點才做完，
  /// 所以再送一樣的之前要再看一次。
  RepayOrder? _late;

  /// 每一份內容的識別碼。改過內容是另一次還款；改回原本的內容，識別碼也要一樣。
  final _refs = <(RepayOrder, String)>[];

  /// 曾經沒收到回應的識別碼。那一次可能已經扣過款，畫面上算好的餘額就不準了。
  final _doubtful = <String>{};

  String _refOf(RepayOrder order) {
    for (final (known, ref) in _refs) {
      if (known.sameAs(order)) return ref;
    }
    final ref = newClientRef(Random.secure());
    _refs.add((order, ref));
    return ref;
  }

  bool get waiting => _sent != null;

  /// [recheck] 在送出前最後看一次欠款，變了就回傳原因，這次先不送。
  Future<RepayOutcome> send(
    RepayOrder order, {
    required Future<String?> Function() recheck,
  }) async {
    if (waiting) return check();
    try {
      if (order.single == null) {
        final now = await _recorded(order);
        if (_late case final late? when late.sameAs(order)) {
          final done = await _find(order, now);
          if (done != null) return RepayRecorded(done);
        }
        _before = now;
        _late = null;
      }
      if (await recheck() case final reason?) return RepayRefused(reason);
    } catch (error) {
      // 這一次還沒有送出任何東西。
      return RepayRefused(readFailure(error));
    }
    _sent = order;
    if (order.single != null) {
      final first = await _transfer(order);
      return first is RepayUnsure ? check() : first;
    }
    final ref = _refOf(order);
    try {
      final reply = await run(
        () => _api.creditCardRepayment({
          'fromAccountId': order.payerId,
          'date': order.day,
          'totalAmount': order.total,
          'clientRef': ref,
        }),
      );
      // 伺服器說這是以前記好的那一次，回傳的餘額是當時的，不是現在的。
      final fresh = reply['inserted'] != false;
      final lines = [
        for (final row in reply['allocations'] as List)
          _line(
            RepaymentAllocation.fromJson((row as Map).cast<String, dynamic>()),
            fresh: fresh,
          ),
      ];
      _sent = null;
      return RepayRecorded(RepayDone(order, lines));
    } catch (error) {
      if (outcomeUnknown(error)) return check();
      _sent = null;
      return RepayRefused(plainError(error));
    }
  }

  static RepayLine _line(RepaymentAllocation part, {required bool fresh}) =>
      RepayLine(
        name: part.cardName,
        currency: part.cardCurrency,
        amount: part.amount,
        cardAmount: part.amountInCardCurrency,
        balance: fresh ? part.balanceAfter : null,
      );

  /// 只還一張卡：從付款帳戶轉到卡片。
  Future<RepayOutcome> _transfer(RepayOrder order) async {
    final card = order.single!;
    final ref = _refOf(order);
    try {
      final reply = await run(
        () => _api.transfer({
          'fromId': order.payerId,
          'toId': card.id,
          'amount': order.total,
          'date': order.day,
          'note': trKey('uiAppAccRepayNote'),
          'clientRef': ref,
        }),
      );
      if (reply['transferIn'] is! Map) {
        _doubtful.add(ref);
        return const RepayUnsure();
      }
    } catch (error) {
      if (outcomeUnknown(error)) {
        _doubtful.add(ref);
        return const RepayUnsure();
      }
      _sent = null;
      return RepayRefused(plainError(error));
    }
    _sent = null;
    return RepayRecorded(
      RepayDone(order, [
        RepayLine(
          name: card.name,
          currency: card.currency,
          amount: card.amount,
          cardAmount: card.cardAmount,
          balance: _doubtful.contains(ref) ? null : -card.left,
        ),
      ]),
    );
  }

  /// 確認上次送出的還款有沒有記到。
  Future<RepayOutcome> check() async {
    final order = _sent!;
    if (order.single != null) return _transfer(order);
    final RepayDone? done;
    try {
      done = await _find(order, await _recorded(order));
    } catch (_) {
      return const RepayUnsure();
    }
    _sent = null;
    if (done != null) return RepayRecorded(done);
    _late = order;
    return RepayRefused(trKey('uiAppAccRepayNotSaved'));
  }

  /// 送出之後才多出來、總額相同的那一筆。
  Future<RepayDone?> _find(RepayOrder order, Set<String> now) async {
    for (final id in now.difference(_before)) {
      final summary = RepaymentSummary.fromJson(
        await run(() => _api.getRepaymentSummary(id)),
      );
      if (summary.totalAmount != order.total) continue;
      return RepayDone(order, [
        for (final part in summary.allocations)
          RepayLine(
            name: part.cardName,
            currency: part.cardCurrency,
            amount: part.amount,
            cardAmount: part.amountInCardCurrency,
          ),
      ]);
    }
    return null;
  }

  /// 這個帳戶在那一天的還款紀錄。
  Future<Set<String>> _recorded(RepayOrder order) async {
    final ids = <String>{};
    var page = 1;
    while (true) {
      final reply = await run(
        () => _api.transactions(
          dateFrom: order.day,
          dateTo: order.day,
          accountId: order.payerId,
          page: page,
          pageSize: 200,
        ),
      );
      for (final row in reply.items.whereType<Map>()) {
        final id = Txn.fromJson(row.cast<String, dynamic>()).repaymentSummaryId;
        if (id.isNotEmpty) ids.add(id);
      }
      if (page >= reply.pages) return ids;
      page++;
    }
  }
}
