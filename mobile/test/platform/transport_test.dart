// 下載與上傳：用真的連線測，斷線、很大的檔案和途中換人都要和實際一樣。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/platform/exchange_folder.dart';
import 'package:assetpilot/platform/file_exchange.dart' show FileTrouble;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final api = ApiClient.instance;
  late Directory temp;
  late HttpServer server;
  late Future<void> Function(HttpRequest request) answer;
  final seen = <({String method, String path, HttpHeaders headers})>[];

  Future<void> signIn(String cookie) async {
    FlutterSecureStorage.setMockInitialValues({'authCookie': cookie});
    await api.init();
  }

  setUp(() async {
    HttpOverrides.global = null; // 測試環境預設不讓連線
    SharedPreferences.setMockInitialValues({});
    temp = await Directory.systemTemp.createTemp('transport');
    ExchangeFolder.forget();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => temp.path,
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    seen.clear();
    server.listen((request) async {
      seen.add((
        method: request.method,
        path: '${request.uri}',
        headers: request.headers,
      ));
      try {
        await answer(request);
      } catch (_) {
        // 測試故意中斷的連線
      }
    });
    ApiClient.testClientFactory = () => _Local(server.port);
    await signIn('authToken=evan');
  });

  tearDown(() async {
    ApiClient.testClientFactory = null;
    await api.setActiveLedgerId('');
    await server.close(force: true);
    await temp.delete(recursive: true);
  });

  /// 暫存資料夾裡還留著的檔案。
  List<File> left() =>
      temp.listSync(recursive: true).whereType<File>().toList();

  Future<Object?> failure(Future<Object?> work) =>
      work.then<Object?>((_) => null, onError: (Object e) => e);

  Future<void> say(HttpRequest r, int status, Object body) {
    r.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    return r.response.close();
  }

  test('下載：內容、檔名、種類與標頭', () async {
    await api.setActiveLedgerId('shared:home');
    answer = (r) {
      r.response.headers
        ..set('content-type', 'text/csv; charset=utf-8')
        ..set(
          'content-disposition',
          "attachment; filename=\"x.csv\"; filename*=UTF-8''%E4%BA%A4%E6%98%93.csv",
        );
      r.response.write('日期,金額\n');
      return r.response.close();
    };
    final progress = <(int, int?)>[];
    final got = await api.download(
      '/api/transactions/export?format=csv',
      fallbackName: 'a.csv',
      onProgress: (done, total) => progress.add((done, total)),
    );
    expect(got.name, '交易.csv');
    expect(got.mime, 'text/csv');
    expect(await got.file.readAsString(), '日期,金額\n');
    expect(progress.last, (14, 14), reason: '收完時一定要說 100%');
    final headers = seen.single.headers;
    expect(headers.value('cookie'), 'authToken=evan');
    expect(headers.value('origin'), 'https://asset.shao.one');
    expect(headers.value('x-ledger-id'), 'shared:home');
  });

  test('不屬於帳本的下載不帶帳本標頭，內容照樣送出', () async {
    await api.setActiveLedgerId('shared:home');
    Object? body;
    answer = (r) async {
      body = jsonDecode(await utf8.decodeStream(r));
      r.response.headers.removeAll('content-type');
      r.response.add([1, 2, 3]);
      await r.response.close();
    };
    final got = await api.download(
      '/api/database/export',
      method: 'POST',
      body: {'passphrase': 'long enough phrase'},
      fallbackName: 'backup.apb',
    );
    expect(body, {'passphrase': 'long enough phrase'});
    expect(got.name, 'backup.apb');
    expect(got.mime, 'application/octet-stream');
    expect(seen.single.headers.value('x-ledger-id'), isNull);
  });

  test('300 MB 的備份邊收邊寫，不會占滿記憶體', () async {
    const pieces = 300;
    final piece = Uint8List(1 << 20);
    answer = (r) async {
      // 和伺服器一樣用分段傳輸，不說總共多大。
      r.response.headers.chunkedTransferEncoding = true;
      for (var i = 0; i < pieces; i++) {
        r.response.add(piece);
        await r.response.flush();
      }
      await r.response.close();
    };
    final before = ProcessInfo.currentRss;
    var most = 0;
    final got = await api.download(
      '/api/database/export',
      method: 'POST',
      fallbackName: 'backup.apb',
      onProgress: (done, total) {
        if (ProcessInfo.currentRss > most) most = ProcessInfo.currentRss;
      },
    );
    expect(await got.file.length(), pieces << 20);
    // 電腦很忙時清得慢，會多用一些；整份放進去的話一定超過 300 MB。
    expect(most - before, lessThan(250 << 20), reason: '整份放進記憶體了');
  });

  for (final sized in [true, false]) {
    test('下載到一半斷線（${sized ? '知道' : '不知道'}大小）：不能當成下載好，也不留下半個檔案', () async {
      final broken = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(broken.close);
      broken.listen((socket) async {
        await socket.first;
        socket.write(
          'HTTP/1.1 200 OK\r\ncontent-type: application/zip\r\n'
          '${sized ? 'content-length: 1000\r\n\r\n' : 'transfer-encoding: chunked\r\n\r\n190\r\n'}'
          '${'7' * 400}${sized ? '' : '\r\n'}',
        );
        await socket.flush();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        socket.destroy();
      });
      ApiClient.testClientFactory = () => _Local(broken.port);
      var received = 0;
      final error = await failure(
        api.download(
          '/api/account/data-bundle',
          fallbackName: 'a.zip',
          onProgress: (done, _) => received = done,
        ),
      );
      expect(received, 400, reason: '要真的收到一半');
      expect(error, isA<ApiException>());
      expect((error! as ApiException).statusCode, 0);
      expect(left(), isEmpty);
    });
  }

  test('錯誤和其他端點一樣：代碼、說明與要先確認身分', () async {
    answer = (r) => say(r, 403, {'error': '請重新登入', 'reauthRequired': true});
    final denied = await failure(
      api.download('/api/database/export', method: 'POST', fallbackName: 'a'),
    );
    expect(denied, isA<ApiException>());
    expect((denied! as ApiException).reauthRequired, isTrue);
    expect('$denied', '請重新登入');
    answer = (r) => say(r, 422, {
      'error': 'RESTORE_FAILED_ROLLED_BACK',
      'message': '資料維持原狀',
      'beforeRestorePath': 'backups/before.apb',
    });
    final file = await File('${temp.path}/a.apb').writeAsBytes([1]);
    final refused = await failure(
      api.upload('/api/database/import', file, field: 'file'),
    ) as ApiException;
    expect(refused.code, 'RESTORE_FAILED_ROLLED_BACK');
    expect(refused.message, '資料維持原狀');
    expect(refused.snapshotPath, 'backups/before.apb');
    answer = (r) {
      r.response.statusCode = 404;
      return r.response.close();
    };
    final old = await failure(
      api.download('/api/x', fallbackName: 'a'),
    ) as ApiException;
    expect(old.serverOld, isTrue);
  });

  test('200 但其實是網頁（公共 Wi-Fi 的登入頁）：不能存成檔案', () async {
    answer = (r) {
      r.response.headers.contentType = ContentType.html;
      r.response.write('<html>請登入 Wi-Fi</html>');
      return r.response.close();
    };
    expect(
      await failure(api.download('/api/x', fallbackName: 'a.csv')),
      isFormatException,
    );
    expect(left(), isEmpty);
  });

  test('閘道暫時沒有回應：下載自己再試一次，寫入不會', () async {
    answer = (r) => seen.length == 1
        ? say(r, 503, {'error': 'x'})
        : (r.response..write('ok')).close();
    await api.download('/api/accounts/export', fallbackName: 'a.csv');
    expect(seen, hasLength(2));
    seen.clear();
    answer = (r) => say(r, 503, {'error': 'x'});
    await failure(
      api.download('/api/database/export', method: 'POST', fallbackName: 'a'),
    );
    expect(seen, hasLength(1));
  });

  test('401 會登出，但說的是舊登入時不會把新的登出', () async {
    answer = (r) => say(r, 401, {'error': '請先登入'});
    await failure(api.download('/api/x', fallbackName: 'a'));
    expect(api.isLoggedIn, isFalse);
    await signIn('authToken=old');
    final arrived = Completer<void>(), go = Completer<void>();
    answer = (r) async {
      arrived.complete();
      await go.future;
      await say(r, 401, {'error': '請先登入'});
    };
    final slow = failure(api.download('/api/x', fallbackName: 'a'));
    await arrived.future;
    await signIn('authToken=new');
    go.complete();
    expect(await slow, isA<ApiException>());
    expect(api.isLoggedIn, isTrue);
  });

  test('下載到一半登出：不把上一個人的檔案交出來', () async {
    final half = Completer<void>(), go = Completer<void>();
    answer = (r) async {
      if (r.uri.path == '/api/auth/logout') return say(r, 200, {'ok': true});
      r.response.headers.chunkedTransferEncoding = true;
      r.response.add([1, 2, 3]);
      await r.response.flush();
      half.complete();
      await go.future;
      r.response.add([4]);
      await r.response.close();
    };
    final download = failure(
      api.download('/api/account/data-bundle', fallbackName: 'a.zip'),
    );
    await half.future;
    await api.logout();
    go.complete();
    expect(await download, isA<ApiException>());
    expect(left(), isEmpty);
  });

  test('手機空間不夠：說得出是手機的問題，不是網路', () async {
    answer = (r) => (r.response..write('內容')).close();
    await api
        .download('/api/x', fallbackName: 'a')
        .then((v) => v.file.delete());
    final folder = temp.listSync().whereType<Directory>().single;
    await folder.delete(recursive: true);
    await File(folder.path).writeAsString('資料夾建不起來');
    expect(
      await failure(api.download('/api/x', fallbackName: 'a')),
      isA<FileTrouble>(),
    );
    await File(folder.path).delete();
  });

  test('上傳表單：欄位、檔名、進度與回應', () async {
    late String body;
    int? length;
    answer = (r) async {
      length = r.contentLength;
      body = await utf8.decodeStream(r);
      await say(r, 200, {'ok': true});
    };
    final file = await File('${temp.path}/x').writeAsString('備份內容');
    final progress = <(int, int)>[];
    final reply = await api.upload(
      '/api/database/import',
      file,
      field: 'file',
      filename: '我的備份.apb',
      fields: {'passphrase': '很長的密碼片語'},
      onProgress: (sent, total) => progress.add((sent, total)),
    );
    expect(reply, {'ok': true});
    expect(length, greaterThan(0), reason: '伺服器先看大小，太大的不用傳完才拒絕');
    expect(body, contains('name="file"; filename="我的備份.apb"'));
    expect(body, contains('備份內容'));
    expect(body, contains('name="passphrase"'));
    expect(body, contains('很長的密碼片語'));
    expect(progress.last, (12, 12));
    expect(file.existsSync(), isTrue, reason: '失敗時要能再試，由頁面刪除');
  });

  test('上傳整個檔案，不包表單；帳本標頭是按下去那時的', () async {
    await api.setActiveLedgerId('shared:a');
    late List<int> body;
    answer = (r) async {
      body = await r.fold<List<int>>([], (all, more) => all..addAll(more));
      await say(r, 200, {'imported': 1});
    };
    final file = await File('${temp.path}/x.zip').writeAsBytes([80, 75, 3, 4]);
    final before = ledgerChanges.value;
    final sending = api.upload('/api/transactions/import', file);
    await api.setActiveLedgerId('shared:b');
    await sending;
    expect(body, [80, 75, 3, 4]);
    final headers = seen.single.headers;
    expect(headers.contentType?.mimeType, 'application/octet-stream');
    expect(headers.value('x-ledger-id'), 'shared:a');
    expect(ledgerChanges.value, greaterThan(before + 1));
  });

  test('上傳沒收到回應是不確定，不會自己重送', () async {
    answer = (r) async {
      await r.drain<void>();
      final socket = await r.response.detachSocket(writeHeaders: false);
      socket.destroy();
    };
    final file = await File('${temp.path}/x').writeAsBytes([1]);
    final lost = await failure(api.upload('/api/account/data-bundle', file));
    expect((lost! as ApiException).statusCode, 0);
    expect(seen, hasLength(1));
    answer = (r) => Completer<void>().future;
    final late = await failure(
      api.upload(
        '/api/account/data-bundle',
        file,
        timeout: const Duration(milliseconds: 200),
      ),
    );
    expect((late! as ApiException).statusCode, 0);
  });

  test('伺服器沒收完就拒絕並斷線：看得到原因，或進度停在一半', () async {
    // 有些網站限制上傳大小，不等檔案傳完就回答，再把連線關掉。
    final strict = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(strict.close);
    strict.listen((socket) async {
      await socket.first;
      socket.write(
        'HTTP/1.1 413 Too Large\r\ncontent-length: 0\r\n'
        'connection: close\r\n\r\n',
      );
      await socket.flush();
      socket.destroy();
    });
    ApiClient.testClientFactory = () => _Local(strict.port);
    final file = File('${temp.path}/big')
      ..openSync(mode: FileMode.write).truncateSync(64 << 20);
    var sent = 0;
    final error = await failure(
      api.upload(
        '/api/database/import',
        file,
        field: 'file',
        onProgress: (done, _) => sent = done,
      ),
    ) as ApiException;
    // 頁面靠進度分辨「一定沒有做」和「不確定」。
    printOnFailure('$error $sent');
    expect(error.statusCode == 413 || sent < 64 << 20, isTrue);
  });

  test('檔案已經不在：還沒送出就說清楚', () async {
    answer = (r) => say(r, 200, {});
    final error = await failure(
      api.upload('/api/x', File('${temp.path}/gone')),
    );
    expect(error, isA<FileTrouble>());
    expect(seen, isEmpty);
  });

  test('唯讀帳本不送出', () async {
    await api.setActiveLedgerId('shared:a', readOnly: true);
    final file = await File('${temp.path}/x').writeAsBytes([1]);
    final error = await failure(api.upload('/api/transactions/import', file));
    expect((error! as ApiException).statusCode, 403);
    expect(seen, isEmpty);
  });
}

/// 把正式站的網址換成這台電腦上的伺服器，其他照原本的連線方式。
class _Local extends http.BaseClient {
  _Local(this.port);

  final int port;
  final _inner = IOClient(HttpClient());

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _inner.send(_Moved(request, port));

  @override
  void close() => _inner.close();
}

class _Moved extends http.BaseRequest {
  _Moved(this.from, int port)
    : super(
        from.method,
        from.url.replace(scheme: 'http', host: '127.0.0.1', port: port),
      );

  final http.BaseRequest from;

  @override
  Map<String, String> get headers => from.headers;

  @override
  int? get contentLength => from.contentLength;

  @override
  http.ByteStream finalize() {
    super.finalize();
    return from.finalize();
  }
}
