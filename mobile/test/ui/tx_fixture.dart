// 交易頁測試用的假伺服器：照參數篩選、分頁，並記下收到的要求。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/transactions/tx_filter.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef Json = Map<String, dynamic>;

final fixtureToday = DateTime(2026, 12, 24);

http.Response reply(Object? data, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(data)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Json tx(
  String id,
  String date,
  num amount,
  String category,
  String account,
  String note, [
  Json more = const {},
]) => {
  'id': id,
  'type': 'expense',
  'date': date,
  'amount': amount,
  'originalAmount': amount,
  'currency': 'TWD',
  'fxRate': '1',
  'categoryId': category,
  'accountId': account,
  'toAccountId': '',
  'note': note,
  'linkedId': '',
  'linkedInvoice': null,
  'attachmentCount': 0,
  'tags': <Object>[],
  'updatedAt': 1000,
  'createdAt': DateTime(2026, 12, 22, 19, 42).millisecondsSinceEpoch,
  ...more,
};

Json category(
  String id,
  String name, [
  String parent = '',
  String type = 'expense',
]) => {
  'id': id,
  'name': name,
  'type': type,
  'color': _colors[parent.isEmpty ? id : parent] ?? '',
  'parentId': parent,
};

const _colors = {
  'food': '#B86713',
  'move': '#279584',
  'home': '#794E9A',
  'fun': '#6B7BD4',
  'work': '#26567F',
};

const invoice = {
  'id': 'inv',
  'invoiceNumber': 'AB-12345678',
  'sellerName': '好鄰居超市 中山店',
};

class TxServer {
  TxServer({List<Json>? rows}) : rows = rows ?? sample();

  List<Json> rows;

  /// v7.0.1 以前的伺服器不認得 `mergeTransfers`，一筆轉帳照樣回兩列。
  bool legacy = false;
  final requests = <http.Request>[];

  /// 有給時先問它，回傳 null 才照平常的方式回答。
  http.Response? Function(http.Request request)? override;

  Iterable<http.Request> to(String method, String path) =>
      requests.where((item) => item.method == method && item.url.path == path);

  /// 讀清單的要求。空的月份會另外問一次整本帳有沒有交易，那個只要一筆，不算。
  Iterable<Json> get _lists => [
    for (final request in to('GET', '/api/transactions'))
      if (request.url.queryParameters['limit'] != '1')
        request.url.queryParameters,
  ];

  Json queryAt(int index) => _lists.elementAt(index);

  Json get lastQuery => _lists.last;

  static final categories = [
    category('food', '餐飲'),
    category('breakfast', '早餐', 'food'),
    category('lunch', '午餐', 'food'),
    category('dinner', '晚餐', 'food'),
    category('drink', '飲料', 'food'),
    category('snack', '點心', 'food'),
    category('move', '交通'),
    category('metro', '捷運', 'move'),
    category('taxi', '計程車', 'move'),
    category('home', '居家'),
    category('daily', '日用品', 'home'),
    category('rent', '房租', 'home'),
    category('fun', '娛樂'),
    category('movie', '電影', 'fun'),
    category('work', '工作', '', 'income'),
    category('salary', '薪水', 'work', 'income'),
    category('bonus', '獎金', 'work', 'income'),
  ];

  static final accounts = [
    for (final (id, name, kind) in [
      ('card', '現金回饋卡', 'credit_card'),
      ('pay', '行動支付', 'bank'),
      ('cash', '錢包', 'cash'),
      ('bank', '薪轉戶', 'bank'),
    ])
      {'id': id, 'name': name, 'category': kind, 'currency': 'TWD'},
  ];

  static const tags = [
    {'id': 't-home', 'name': '家用', 'isActive': true},
    {'id': 't-trip', 'name': '日本旅行', 'isActive': true},
    {'id': 't-work', 'name': '可報帳', 'isActive': true},
  ];

  static List<Json> sample() => [
    tx('metro', '2026-12-24', 54, 'metro', 'pay', '捷運'),
    tx('dumpling', '2026-12-24', 170, 'lunch', 'card', '便當', {
      'linkedInvoice': {...invoice, 'id': 'inv2'},
    }),
    tx('egg', '2026-12-24', 82, 'breakfast', 'cash', '轉角早餐店'),
    tx('ramen', '2026-12-23', 390, 'dinner', 'card', '和風拉麵', {
      'attachmentCount': 1,
    }),
    tx('tea', '2026-12-23', 63, 'drink', 'pay', '手搖飲'),
    tx('out', '2026-12-23', 20000, '', 'bank', '', {
      'type': 'transfer_out',
      'toAccountId': 'card',
      'linkedId': 'in',
      'repaymentSummaryId': 'repay',
    }),
    tx('in', '2026-12-23', 20000, '', 'card', '', {
      'type': 'transfer_in',
      'toAccountId': 'bank',
      'linkedId': 'out',
      'repaymentSummaryId': 'repay',
    }),
    tx('market', '2026-12-22', 486, 'daily', 'card', '好鄰居超市', {
      'linkedInvoice': invoice,
      'attachmentCount': 2,
      'tags': [tags.first],
      'aiCreated': 1,
    }),
    tx('coffee', '2026-12-22', 130, 'drink', 'pay', '轉角咖啡'),
    tx('hotel', '2026-12-21', 5880, 'movie', 'card', '日本旅行訂金', {
      'originalAmount': 28000,
      'currency': 'JPY',
      'fxRate': '0.21',
      'linkedId': 'fee',
      'tags': [tags[1]],
    }),
    tx('fee', '2026-12-21', 88, '', 'card', '國外刷卡手續費', {
      'isFxFee': 1,
      'linkedId': 'hotel',
    }),
    tx('rent', '2026-12-05', 18000, 'rent', 'bank', '房租', {
      'sourceRecurringName': '每月房租',
      'scheduledDate': '2026-12-05',
    }),
    tx('salary', '2026-12-05', 68500, 'salary', 'bank', '十一月薪水', {
      'type': 'income',
    }),
  ];

  /// 名稱很長、金額到九位數的資料，用來看會不會溢出。
  static List<Json> extreme() => [
    tx(
      'long',
      '2026-12-24',
      123456789,
      'daily',
      'card',
      '這是一個非常非常長的店名加上分店名稱再加上活動名稱一直到第三行都還寫不完',
    ),
    tx('usd', '2026-12-24', 38765432, 'rent', 'bank', '海外不動產頭期款', {
      'originalAmount': 1234567.89,
      'currency': 'USD',
      'fxRate': '31.4',
      'linkedInvoice': invoice,
      'attachmentCount': 3,
      'excludeFromStats': 1,
      'aiCreated': 1,
    }),
    tx('big-out', '2026-12-24', 987654321, '', 'bank', '', {
      'type': 'transfer_out',
      'toAccountId': 'card',
      'linkedId': 'big-in',
    }),
    tx('big-income', '2026-12-24', 123456789, 'bonus', 'bank', '獎金', {
      'type': 'income',
    }),
  ];

  http.Response _answer(http.Request request) {
    final path = request.url.path;
    final query = request.url.queryParameters;
    if (request.method == 'GET' && path == '/api/transactions') {
      return reply(_list(query));
    }
    if (path.startsWith('/api/transactions/batch-')) {
      final body = jsonDecode(request.body) as Json;
      final ids = {...body['ids'] as List};
      if (path.endsWith('delete')) {
        rows = [
          for (final row in rows)
            if (!ids.contains(row['id']) && !ids.contains(row['linkedId'])) row,
        ];
      } else if (path.endsWith('update')) {
        rows = [
          for (final row in rows)
            // 轉帳的另一邊跟著改。
            ids.contains(row['id']) ||
                    '${row['type']}'.startsWith('transfer') &&
                        ids.contains(row['linkedId'])
                ? {...row, ...body['fields'] as Json, 'updatedAt': 2000}
                : row,
        ];
      } else {
        final chosen = {...body['tagIds'] as List};
        rows = [
          for (final row in rows)
            ids.contains(row['id'])
                ? {
                    ...row,
                    'tags': [
                      for (final tag in row['tags'] as List)
                        if (!chosen.contains(tag['id'])) tag,
                      if (body['action'] == 'add')
                        ...tags.where((tag) => chosen.contains(tag['id'])),
                    ],
                  }
                : row,
        ];
      }
      return reply({'updated': ids.length});
    }
    if (path.endsWith('/file')) return reply({'error': 'no file'}, 404);
    if (request.method == 'GET' && path.startsWith('/api/transactions/')) {
      final row = rows
          .where((row) => row['id'] == path.split('/').last)
          .firstOrNull;
      if (row == null) return reply({'error': '找不到交易'}, 404);
      return reply({
        for (final MapEntry(:key, :value) in row.entries)
          // 單筆的 API 沒有回傳這些欄位。
          if (!const {
            'linkedInvoice',
            'aiCreated',
            'noteAiModified',
            'repaymentSummaryId',
          }.contains(key))
            key: value,
        'attachments': [
          for (var i = 0; i < (row['attachmentCount'] as int); i++)
            {'id': 'photo$i'},
        ],
      });
    }
    return switch (path) {
      '/api/categories' => reply(categories),
      '/api/accounts' => reply(accounts),
      '/api/tags' => reply(tags),
      '/api/invoices/inv' => reply(invoiceDetail()),
      '/api/invoices/inv2' => reply({
        ...invoiceDetail(),
        'id': 'inv2',
        'transactionId': 'dumpling',
        'items': <Object>[],
      }),
      _ => reply({'error': '沒有這個路徑 $path'}, 404),
    };
  }

  static Json invoiceDetail({String? milk = 'breakfast'}) => {
    ...invoice,
    'transactionId': 'market',
    'issueDate': '2026-12-22',
    'invoiceTotal': 506,
    'paidAmount': 486,
    'voucherAmount': 20,
    'allocationStatus': 'ready',
    'items': [
      for (final (id, name, quantity, price, net, categoryId) in [
        ('milk', '鮮奶 936ml', 1, 92, 92, milk),
        ('toast', '麵包', 1, 45, 45, null),
        ('soap', '清理用品', 2, 74.5, 129, null),
        ('banana', '水果', 1, 56, 56, 'snack'),
      ])
        {
          'id': id,
          'name': name,
          'quantity': '$quantity',
          'unitPrice': price,
          'subtotal': price * quantity,
          'netAmount': net,
          'categoryId': categoryId,
        },
    ],
  };

  bool _tagged(Json row, Map<String, String> query) {
    final wanted = [...?query['tagIds']?.split(',')];
    final has = {for (final tag in row['tags'] as List) tag['id']};
    return wanted.isEmpty ||
        (query['tagMode'] == 'all'
            ? wanted.every(has.contains)
            : wanted.any(has.contains));
  }

  /// 和伺服器一樣：同樣金額的，日期新的在前。測試資料本來就由新到舊。
  List<Json> _sorted(Iterable<Json> found, String? sort) {
    final list = [...found.indexed];
    int by(Json a, Json b) => switch (sort) {
      'date_asc' => '${a['date']}'.compareTo('${b['date']}'),
      'amount_desc' => (b['amount'] as num).compareTo(a['amount'] as num),
      'amount_asc' => (a['amount'] as num).compareTo(b['amount'] as num),
      _ => 0,
    };
    list.sort((a, b) {
      final order = by(a.$2, b.$2);
      return order == 0 ? a.$1 - b.$1 : order;
    });
    return [for (final (_, row) in list) row];
  }

  Json _list(Map<String, String> query) {
    bool matches(Json row) {
      final date = row['date'] as String;
      final type = '${row['type']}';
      final wanted = query['type'];
      final keyword = query['keyword'];
      final stats =
          row['excludeFromStats'] != 1 && !type.startsWith('transfer');
      return date.compareTo(query['dateFrom'] ?? '') >= 0 &&
          date.compareTo(query['dateTo'] ?? '9999') <= 0 &&
          (wanted == null || type.startsWith(wanted)) &&
          (query['includedInStats'] != '1' || stats) &&
          (query['accountId'] == null ||
              row['accountId'] == query['accountId']) &&
          (query['categoryId'] == null ||
              row['categoryId'] == query['categoryId'] ||
              categories.any(
                (item) =>
                    item['id'] == row['categoryId'] &&
                    item['parentId'] == query['categoryId'],
              )) &&
          _tagged(row, query) &&
          (keyword == null ||
              '${row['note']}${row['amount']}'.contains(keyword));
    }

    var found = _sorted(rows.where(matches), query['sort']);
    if (query['mergeTransfers'] == '1' && !legacy) {
      final outs = {
        for (final row in found)
          if (row['type'] == 'transfer_out') row['id'],
      };
      found = [
        for (final row in found)
          if (row['type'] != 'transfer_in' || !outs.contains(row['linkedId']))
            row,
      ];
    }
    final counted = found.where(
      (row) =>
          row['excludeFromStats'] != 1 && !'${row['type']}'.startsWith('tr'),
    );
    num sum(Iterable<Json> part) =>
        part.fold(0, (total, row) => total + (row['amount'] as num));
    final income = sum(counted.where((row) => row['type'] == 'income'));
    final expenses = counted.where((row) => row['type'] == 'expense');
    final limit = int.parse(query['limit'] ?? '20');
    final page = int.parse(query['page'] ?? '1');
    return {
      'data': found.skip((page - 1) * limit).take(limit).toList(),
      'total': found.length,
      'page': page,
      'totalPages': (found.length / limit).ceil(),
      if (query['summary'] == '1')
        'summary': {
          'income': income,
          'expense': sum(expenses),
          'net': income - sum(expenses),
          'days': {
            for (final date in {for (final row in found) row['date'] as String})
              date: {
                'expense': sum(expenses.where((row) => row['date'] == date)),
              },
          },
        },
    };
  }

  Future<void> install({bool readOnly = false}) async {
    SharedPreferences.setMockInitialValues({});
    await ApiClient.instance.setActiveLedgerId(
      'personal:fixture',
      readOnly: readOnly,
    );
    txTodayOverride = fixtureToday;
    ApiClient.testClientFactory = () => MockClient((request) async {
      requests.add(request);
      return override?.call(request) ?? _answer(request);
    });
    addTearDown(() async {
      ApiClient.testClientFactory = null;
      imageCache.clear();
      txTodayOverride = null;
      await ApiClient.instance.clearActiveLedger();
    });
  }
}

/// 照片改由假的來源提供。結束前要用 [realPhotos] 還原，測試框架會檢查。
void fakePhotos() => debugNetworkImageHttpClientProvider = _PhotoClient.new;

void realPhotos() {
  debugNetworkImageHttpClientProvider = null;
  imageCache.clear();
}

/// 等假照片解碼完再畫。
Future<void> loadPhotos(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  await tester.pump();
}

/// 不管要哪一張照片，都給同一張圖。
class _PhotoClient implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _PhotoRequest();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _PhotoRequest implements HttpClientRequest {
  @override
  final HttpHeaders headers = _PhotoHeaders();

  @override
  Future<HttpClientResponse> close() async => _PhotoResponse();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _PhotoHeaders implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _PhotoResponse extends Stream<List<int>> implements HttpClientResponse {
  static final _bytes = File('assets/google-play-feature-graphic.png')
      .readAsBytesSync();

  @override
  int get statusCode => 200;

  @override
  int get contentLength => _bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(_bytes).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
