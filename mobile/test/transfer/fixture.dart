// 匯入匯出測試用的假伺服器。帳本、登入與後台沿用設定頁的，這裡只加匯入、匯出、
// 資料包、進度和操作紀錄。欄位與狀態碼照 server/internal 的 imports、stockfiles、
// export、userdata 與 adminusers。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/platform/exchange_folder.dart';
import 'package:assetpilot/platform/file_exchange.dart';
import 'package:assetpilot/screens/transfer/bundle_job.dart';
import 'package:assetpilot/screens/transfer/import_job.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../settings/steps.dart';

export '../settings/steps.dart';

const header = '日期,類型,金額,帳戶,備註\r\n';

class TransferServer extends SettingsServer {
  final files = FakeFileExchange();
  List<Json> accounts = [
    {'id': 'a', 'name': '錢包', 'currency': 'TWD'},
  ];
  List<Json> booked = [];

  /// 操作紀錄，新的在前。
  List<Json> log = [];
  Json progress = {'active': false};

  /// 下一次匯入怎麼回答。null 是照常寫入。
  FutureOr<http.Response> Function(Json body, String action)? importAnswer;
  Future<http.Response> Function(List<int> bytes)? bundleAnswer;

  /// 資料包傳到第幾個位元組時斷線。
  int? bundleCutAt;

  /// 每次匯入送出的內容和帳本標頭。
  final imports = <({String path, String ledger, List<Json> rows})>[];
  final downloads = <({Uri url, String ledger})>[];
  final bundles = <List<int>>[];
  bool noLog = false;

  /// 下載資料包時，伺服器說有幾張照片讀不到。
  int missingPhotos = 0;

  @override
  Future<void> install() async {
    await super.install();
    final rest = ApiClient.testClientFactory!;
    ApiClient.testClientFactory = () => MockClient.streaming((
      request,
      body,
    ) async {
      if (bundleCutAt case final at?
          when request.method == 'POST' &&
              request.url.path == '/api/account/data-bundle') {
        if (at > 0) await body.first;
        throw http.ClientException('Broken pipe', request.url);
      }
      final bytes = await body.toBytes();
      final copy = http.Request(request.method, request.url)
        ..headers.addAll(request.headers)
        ..bodyBytes = bytes;
      if (!down) {
        if (_transfer(copy) case final answer?) return _stream(await answer);
      }
      return rest().send(copy);
    });
    FileExchange.instance = files;
    ExchangeFolder.forget();
    addTearDown(() {
      FileExchange.instance = PhoneFileExchange();
      ImportJob.instance.clear();
      BundleJob.instance.clear();
    });
  }

  http.StreamedResponse _stream(http.Response r) => http.StreamedResponse(
    Stream.value(r.bodyBytes),
    r.statusCode,
    headers: r.headers,
    contentLength: r.bodyBytes.length,
  );

  /// 記下一次操作，和伺服器寫的格式相同。
  void record(
    String action, {
    bool success = true,
    required Json metadata,
    String ledger = '',
  }) => log = [
    {
      'id': 'log${log.length + 1}',
      'user_id': 'u1',
      'action': action,
      'result': success ? 'success' : 'failed',
      'metadata': {...metadata, if (ledger.isNotEmpty) 'ledger_id': ledger},
    },
    ...log,
  ];

  FutureOr<http.Response>? _transfer(http.Request request) {
    final path = request.url.path;
    final ledger = request.headers['x-ledger-id'] ?? '';
    final query = request.url.queryParameters;
    if (path == '/api/user/data-audit') {
      requests.add(request);
      if (noLog) return notFound;
      return reply({
        'data': [
          for (final row in log)
            if (row['action'] == query['action']) row,
        ],
        'total': log.length,
      });
    }
    if (path == '/api/imports/progress') return reply(progress);
    if (path == '/api/accounts') return reply(accounts);
    if (path == '/api/transactions' && query.containsKey('dateFrom')) {
      return reply({'items': booked, 'data': booked, 'total': booked.length});
    }
    if (path.endsWith('/import')) {
      requests.add(request);
      final body = jsonDecode(request.body) as Json;
      final rows = (body['rows'] as List).cast<Json>();
      imports.add((path: path, ledger: ledger, rows: rows));
      final action = 'import_${path.split('/')[2].replaceAll('-', '_')}';
      final answer = importAnswer;
      return answer == null
          ? _import(rows, action, ledger)
          : answer(body, action);
    }
    if (path.endsWith('/export')) {
      requests.add(request);
      downloads.add((url: request.url, ledger: ledger));
      final excel = query['format'] == 'xlsx';
      return http.Response.bytes(
        utf8.encode('\uFEFF日期\r\n'),
        200,
        headers: {
          'content-type': excel
              ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
              : 'text/csv; charset=utf-8',
          'content-disposition':
              'attachment; filename="${path.split('/')[2]}-20261224.${excel ? 'xlsx' : 'csv'}"',
        },
      );
    }
    if (path == '/api/account/data-bundle') {
      requests.add(request);
      if (request.method == 'GET') {
        downloads.add((url: request.url, ledger: ledger));
        return http.Response.bytes(
          [80, 75, 3, 4],
          200,
          headers: {
            'content-type': 'application/zip',
            'content-disposition':
                'attachment; filename="assetpilot-backup-u1-1.zip"',
            if (missingPhotos > 0) 'x-assetpilot-missing-photos': '$missingPhotos',
          },
        );
      }
      bundles.add(request.bodyBytes);
      return bundleAnswer?.call(request.bodyBytes) ??
          reply({
            'ok': true,
            'message': '還原完成：新增 3 筆、略過 2 筆已存在資料、還原圖片 1 張',
            'perTable': <String, dynamic>{},
            'attachmentsRestored': 1,
            'attachmentsFailed': 0,
          });
    }
    return null;
  }

  http.Response _import(List<Json> rows, String action, String ledger) {
    final errors = [
      for (final (index, row) in rows.indexed)
        if ('${row['日期']}'.startsWith('壞'))
          {'row': index + 2, 'reason': '日期不存在，或格式不是 YYYY-MM-DD'},
    ];
    final imported = rows.length - errors.length;
    record(
      action,
      ledger: ledger,
      metadata: {
        'rows': rows.length,
        'imported': imported,
        'skipped': errors.length,
        'errors': errors.length,
      },
    );
    return reply({
      'imported': imported,
      'skipped': errors.length,
      'errors': errors,
      'warnings': <Object>[],
      'created': {
        'categories': <String>[],
        'accounts': <String>['新帳戶'],
      },
    });
  }

  /// 使用者接下來會挑到這個檔案。
  void willPick(Object content, {String name = '交易.csv', int? size}) {
    final folder = Directory.systemTemp.createTempSync('transfer-test');
    addTearDown(() {
      if (folder.existsSync()) folder.deleteSync(recursive: true);
    });
    final bytes = content is String
        ? utf8.encode('\uFEFF$content')
        : content as List<int>;
    final file = File('${folder.path}/picked')..writeAsBytesSync(bytes);
    files.next = PickedFile(file: file, name: name, size: size ?? bytes.length);
  }
}

/// 檔案的讀寫在測試的假時間外面進行，要真的等一下。
Future<void> settleFiles(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  // 電腦很忙時檔案會寫得比較久，匯出和下載的按鈕還在轉就再等，最多真的等 5 秒。
  // 匯入的大按鈕會轉到查出結果為止，不等它。
  final working = find.byWidgetPredicate(
    (one) => one is ApButton && one.busy && !one.large,
  );
  for (var i = 0; i < 500 && working.evaluate().isNotEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// 大的檔案在另一個執行緒解析，等到 [what] 出現，最多 10 秒。
Future<void> waitFor(WidgetTester tester, Finder what) async {
  for (var i = 0; i < 100 && what.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> pressFiles(WidgetTester tester, Object what) async {
  await press(tester, what);
  await settleFiles(tester);
}
