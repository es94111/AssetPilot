// 發票頁測試用的假伺服器。規則照 server/internal/invoices 的 edit.go、read.go。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/transactions/tx_filter.dart';
import 'package:assetpilot/ui/ui.dart' show setAmountsHidden;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../settings/settings_rows.dart'
    show Json, ledgerRow, personalLedger, reply;
import '../ui/tx_fixture.dart' show TxServer, tx;

export '../settings/settings_rows.dart'
    show Json, ledgerRow, personalLedger, reply;
export '../settings/steps.dart'
    show enabled, has, openPage, press, settle, type;
export '../ui/tx_fixture.dart' show tx;

/// 伺服器資料庫裡的一張發票。
class Slip {
  Slip(
    this.id,
    this.date,
    this.total,
    this.shop, {
    this.number = 'AB00150120',
    this.items = const [],
    this.linked,
    this.ignored = false,
    this.voucher,
    this.covered = false,
    this.method = 'proportional',
  }) : released = ignored;

  final String id, date, shop, number;
  final int total;

  /// 品名與價格。
  final List<(String, int)> items;
  late final categories = List<String?>.filled(items.length, null);
  late final manual = List<int?>.filled(items.length, null);
  String? linked;
  bool ignored, released;
  int? voucher;
  bool covered;
  String method;

  /// 綁定以後支出改過金額，要重新確認分攤。
  bool repriced = false;
}

class InvoicesServer {
  List<Slip> slips = [
    Slip(
      'market',
      '2026-12-23',
      486,
      '好鄰居超市股份有限公司',
      items: const [('鮮乳', 186), ('雞蛋', 120), ('衛生紙', 180)],
    ),
    Slip('store', '2026-12-22', 64, '便利小站', number: 'CD10000002'),
    Slip('coffee', '2026-12-22', 130, '轉角咖啡', number: 'CD10000003'),
    Slip(
      'ramen',
      '2026-10-20',
      390,
      '和風拉麵',
      number: 'CD10000004',
      linked: 'dinner',
      items: const [('拉麵', 300), ('餃子', 90)],
    ),
    Slip('park', '2026-12-01', 40, '停車場', number: 'CD10000005', ignored: true),
  ];

  List<Json> expenses = [
    tx('milk', '2026-12-23', 486, 'daily', 'card', '好鄰居超市'),
    tx('other', '2026-12-23', 480, 'dinner', 'cash', '聚餐'),
    tx('later', '2026-12-21', 486, 'dinner', 'cash', '火鍋'),
    tx('dinner', '2026-10-20', 390, 'dinner', 'card', '和風拉麵'),
    tx('coffee-old', '2026-11-02', 120, 'drink', 'pay', '轉角咖啡'),
  ];

  List<Json> ledgers = [
    ledgerRow(personalLedger, 'Personal'),
    ledgerRow('home', '我們家', members: 3),
  ];

  bool configured = true;
  bool connected = true;
  String method = 'proportional';
  Json synced = {'imported': 0, 'matched': 0};

  bool down = false;
  final requests = <http.Request>[];

  /// 做完了但回應不見，例如 `PATCH /api/invoices/market`。只發生一次。
  final lost = <String>{};

  /// 沒有做就斷線。只發生一次。
  final cut = <String>{};

  /// 直接回這個狀態。[stuck] 一直回，[refused] 只有一次。
  final refused = <String, (int, Json)>{};
  final stuck = <String, (int, Json)>{};

  /// 等到放行才回答。
  final held = <String, Completer<void>>{};

  /// 已經做好，回應等到放行才到。
  final slow = <String, Completer<void>>{};
  final _refs = <String, String>{};

  Iterable<http.Request> to(String step) =>
      requests.where((r) => '${r.method} ${r.url.path}' == step);
  List<Json> sent(String step) => [
    for (final r in to(step)) jsonDecode(r.body) as Json,
  ];
  Iterable<http.Request> get writes => requests.where((r) => r.method != 'GET');

  Slip slip(String id) => slips.firstWhere((slip) => slip.id == id);
  Json? expense(String? id) =>
      expenses.where((row) => row['id'] == id).firstOrNull;

  Future<void> install({String ledger = personalLedger}) async {
    SharedPreferences.setMockInitialValues({'authCookie': 'authToken=test'});
    ApiClient.testClientFactory = () => MockClient(_handle);
    ConnectivityService.instance.isOnline.value = true;
    await setAmountsHidden(false);
    LedgerClock.reset();
    LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 24, 12);
    txTodayOverride = DateTime(2026, 12, 24);
    await ApiClient.instance.setActiveLedgerId(ledger);
    addTearDown(() async {
      ApiClient.testClientFactory = null;
      LedgerClock.overrideUtcNow = null;
      LedgerClock.reset();
      txTodayOverride = null;
      await setAmountsHidden(false);
      ConnectivityService.instance.isOnline.value = true;
      await ApiClient.instance.setActiveLedgerId('');
    });
  }

  Future<http.Response> _handle(http.Request request) async {
    final step = '${request.method} ${request.url.path}';
    if (down) throw const SocketException('Failed host lookup');
    requests.add(request);
    await held.remove(step)?.future;
    if (cut.remove(step)) throw const SocketException('cut');
    if (refused.remove(step) ?? stuck[step] case (final status, final body)) {
      return reply(body, status);
    }
    final answer = _answer(request, step);
    await slow.remove(step)?.future;
    if (lost.remove(step)) throw const SocketException('lost');
    return answer;
  }

  static http.Response _no(int status, String code, String error) =>
      reply({'error': error, 'code': code}, status);

  http.Response _answer(http.Request request, String step) {
    final parts = request.url.pathSegments;
    final query = request.url.queryParameters;
    final body = request.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(request.body) as Json;
    switch (step) {
      case 'GET /api/ledgers':
        return reply(ledgers);
      case 'GET /api/accounts':
        return reply(TxServer.accounts);
      case 'GET /api/categories':
        return reply(TxServer.categories);
      case 'GET /api/invoices':
        return _list(query);
      case 'GET /api/invoices/settings':
        return _settings;
      case 'PUT /api/invoices/settings':
        method = '${body['allocationMethod']}';
        if (body['token'] != null) connected = true;
        return _settings;
      case 'DELETE /api/invoices/settings':
        connected = false;
        return _settings;
      case 'POST /api/invoices/sync':
        return reply(synced);
      case 'GET /api/transactions':
        return _transactions(query);
      case 'POST /api/transactions':
        return _create(body);
    }
    if (parts case ['api', 'transactions', final id]) {
      final at = expenses.indexWhere((row) => row['id'] == id);
      if (at < 0) return _no(404, 'NotFound', '找不到這筆交易');
      switch (request.method) {
        case 'PUT':
          expenses[at] = {...expenses[at], ...body};
        case 'DELETE':
          expenses.removeAt(at);
          for (final slip in slips) {
            if (slip.linked != id) continue;
            slip
              ..linked = null
              ..released = true;
          }
          return reply({'success': true});
      }
      return reply(expenses[at]);
    }
    if (parts case ['api', 'invoices', final id, ...final rest]) {
      final slip = slips.where((slip) => slip.id == id).firstOrNull;
      if (slip == null) return _no(404, 'NotFound', '找不到這張發票');
      if (rest.isNotEmpty) return _candidates(slip, query['date']!);
      if (request.method == 'PATCH') {
        final problem = _edit(slip, body);
        if (problem != null) return problem;
      }
      return reply(_detail(slip));
    }
    return reply({'error': 'Not Found'}, 404);
  }

  http.Response get _settings => reply({
    'configured': configured,
    'connected': connected,
    'allocationMethod': method,
  });

  bool _taken(String id, [Slip? except]) =>
      slips.any((slip) => slip.linked == id && slip != except);

  bool _pending(Slip slip) =>
      slip.linked == null && !slip.covered && !slip.ignored;

  http.Response _list(Json query) {
    final (page, limit) = (int.parse(query['page']), int.parse(query['limit']));
    final rows = [
      for (final slip in slips)
        if (query['bindingStatus'] == null ||
            (query['bindingStatus'] == 'linked') == (slip.linked != null))
          slip,
    ]..sort((a, b) => b.date.compareTo(a.date));
    final linked = slips.where((slip) => slip.linked != null).length;
    return reply({
      'invoices': [
        for (final slip in rows.skip((page - 1) * limit).take(limit))
          _row(slip),
      ],
      'counts': {
        'total': slips.length,
        'linked': linked,
        'unlinked': slips.length - linked,
        'pending': slips.where(_pending).length,
      },
      'page': page,
      'limit': limit,
    });
  }

  Json _row(Slip slip) {
    final same = expenses.where(
      (row) => row['date'] == slip.date && row['amount'] == slip.total,
    );
    return {
      'id': slip.id,
      'invoiceNumber': slip.number,
      'issueDate': slip.date,
      'sellerName': slip.shop,
      'invoiceTotal': slip.total,
      'transactionId': slip.linked,
      'paidAmount': switch (expense(slip.linked)) {
        final paid? => paid['amount'],
        null => slip.covered || slip.total == 0 ? 0 : null,
      },
      'voucherAmount': slip.voucher,
      'fullyVoucherCovered': slip.covered,
      'bindingStatus': slip.linked == null ? 'unlinked' : 'linked',
      'matchReason': slip.linked != null
          ? null
          : slip.covered
          ? 'fully_covered'
          : slip.released
          ? 'released'
          : same.isEmpty
          ? 'no_match'
          : 'multiple_matches',
      'allocationMethod': slip.method,
      'ignored': slip.ignored,
    };
  }

  /// 依價格分給每一項，除不盡的從前面補。
  List<int>? _net(Slip slip) {
    final paid = expense(slip.linked)?['amount'] as int?;
    if (paid == null) return null;
    if (slip.method == 'manual') {
      final sum = slip.manual.fold(0, (sum, value) => sum + (value ?? 0));
      return slip.manual.contains(null) || sum != paid
          ? null
          : [for (final value in slip.manual) value!];
    }
    final whole = slip.items.fold(0, (sum, item) => sum + item.$2);
    final shares = [for (final (_, price) in slip.items) price * paid ~/ whole];
    var left = paid - shares.fold(0, (sum, share) => sum + share);
    for (var i = 0; left > 0; i++, left--) {
      shares[i]++;
    }
    return shares;
  }

  Json _detail(Slip slip) {
    final net = slip.items.isEmpty || slip.repriced ? null : _net(slip);
    return {
      ..._row(slip),
      'allocationStatus': slip.linked == null
          ? 'unlinked'
          : slip.items.isEmpty
          ? 'no_items'
          : net == null
          ? 'pending'
          : 'ready',
      'unallocatedAmount': 0,
      'items': [
        for (final (index, (name, price)) in slip.items.indexed)
          {
            'id': '${slip.id}-$index',
            'name': name,
            'quantity': '1',
            'unitPrice': '$price',
            'subtotal': '$price',
            'adjustedSubtotal': '$price',
            'categoryId': slip.categories[index],
            'manualAmount': slip.manual[index],
            'netAmount': net?[index],
          },
      ],
    };
  }

  http.Response? _edit(Slip slip, Json change) {
    if (change.containsKey('transactionId')) {
      final id = change['transactionId'] as String?;
      if (id != null) {
        if (slip.covered) {
          return _no(409, 'InvoiceFullyVoucherCovered', '請先取消全額禮券折抵，再綁定支出');
        }
        if (expense(id) == null) return _no(404, 'NotFound', '找不到這筆新台幣支出');
        if (_taken(id, slip)) {
          return _no(409, 'InvoiceAlreadyLinked', '這筆支出已綁定另一張發票');
        }
      }
      slip
        ..linked = id
        ..released = true
        ..ignored = false;
    } else if (change.containsKey('ignored')) {
      if (slip.linked != null) {
        return _no(409, 'InvoiceAlreadyLinked', '這張發票已綁定支出，請先解除綁定');
      }
      slip
        ..ignored = change['ignored'] as bool
        ..released = true;
    } else {
      final rows = (change['items'] as List).cast<Map>();
      final paid = expense(slip.linked)?['amount'];
      final manual = [for (final row in rows) row['manualAmount'] as int?];
      final sum = manual.fold(0, (sum, value) => sum + (value ?? 0));
      if (change['allocationMethod'] == 'manual' &&
          manual.any((value) => value != null) &&
          '$manual' != '${slip.manual}' &&
          (manual.contains(null) || sum != paid)) {
        return _no(400, 'InvoiceAllocationTotal', '請填寫每個品項，並確認合計等於記帳實付');
      }
      slip
        ..method = '${change['allocationMethod']}'
        ..voucher = change['voucherAmount'] as int?
        ..covered = change['fullyVoucherCovered'] as bool
        ..repriced = false;
      for (final (index, row) in rows.indexed) {
        slip.categories[index] = row['categoryId'] as String?;
        slip.manual[index] = manual[index];
      }
    }
    return null;
  }

  http.Response _candidates(Slip slip, String date) => reply({
    'candidates': [
      for (final row in expenses)
        if (row['date'] == date && !_taken('${row['id']}', slip))
          {
            'id': row['id'],
            'date': date,
            'amount': row['amount'],
            'note': row['note'],
            'accountName': '錢包',
          },
    ],
  });

  http.Response _transactions(Json query) {
    final rows = [
      for (final row in expenses)
        if ('${row['date']}'.compareTo('${query['dateFrom'] ?? ''}') >= 0 &&
            '${row['date']}'.compareTo('${query['dateTo'] ?? '9'}') <= 0 &&
            '${row['note']}'.contains('${query['keyword'] ?? ''}'))
          {
            ...row,
            'linkedInvoice': _taken('${row['id']}')
                ? {'id': 'x', 'invoiceNumber': 'AB12345678', 'sellerName': '店'}
                : null,
          },
    ]..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
    return reply({
      'data': rows,
      'total': rows.length,
      'page': 1,
      'totalPages': 1,
    });
  }

  http.Response _create(Json body) {
    final ref = '${body['clientRef']}';
    if (_refs[ref] case final id?) return reply({'id': id, 'inserted': false});
    final id = 'new${expenses.length}';
    _refs[ref] = id;
    expenses.add(
      tx(
        id,
        '${body['date']}',
        body['amount'] as num,
        '${body['categoryId'] ?? ''}',
        '${body['accountId'] ?? ''}',
        '${body['note']}',
        {'excludeFromStats': false},
      ),
    );
    return reply({'id': id, 'inserted': true}, 201);
  }
}
