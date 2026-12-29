part of '../api_client.dart';

/// 下載好的檔案，在 App 的暫存資料夾。
typedef DownloadedFile = ({File file, String name, String mime});

/// 給 `lib/api/` 底下各功能的端點用。新的端點寫成 `extension XxxApi on ApiClient`，
/// 一個功能一個檔案，不再加進 `api_client.dart`。
extension ApiTransport on ApiClient {
  /// 送一個 JSON 請求，回傳解開的內容。帳本標頭、401、唯讀與通知其他頁都和原本的端點相同。
  Future<dynamic> request(
    String method,
    String path, {
    Object? body,
    Duration? timeout,
  }) => _send(method, path, body: body, timeout: timeout);

  Future<Map<String, dynamic>> getMap(String path) => _getMap(path);

  Future<List<dynamic>> getList(String path) => _getList(path);

  /// 下載成檔案，邊收邊寫，很大的檔案也不會占滿記憶體。
  /// [onHeaders] 在開始收內容以前呼叫一次，名稱都是小寫。
  /// [fallbackName] 是伺服器沒有說檔名時用的。[onProgress] 的 total 不知道時是 null。
  ///
  /// 存好（`FileExchange.save`）或不要了，都要把檔案刪掉。沒有收完時這裡會自己刪，
  /// 並丟出 [ApiException]；200 卻是網頁（例如公共 Wi-Fi 的登入頁）時是 [FormatException]。
  Future<DownloadedFile> download(
    String path, {
    String method = 'GET',
    Object? body,
    required String fallbackName,
    void Function(int received, int? total)? onProgress,
    void Function(Map<String, String> headers)? onHeaders,
  }) async {
    if (method != 'GET') _ensureLedgerWritable(path);
    // 一開始就固定帳本和登入，途中換了也不會拿到別本帳的檔案。
    final headers = _headers(json: body != null, path: path);
    final sentCookie = _cookie;
    final same = _sameLogin();
    final encoded = body == null ? null : jsonEncode(body);
    for (var attempt = 0; ; attempt++) {
      if (!same()) throw _signedOut();
      final client = _fileClient();
      try {
        final request = http.Request(method, _uri(path))
          ..headers.addAll(headers);
        if (encoded != null) request.body = encoded;
        final http.StreamedResponse res;
        try {
          // 伺服器要先把整份備份做好才開始送。
          res = await client.send(request).timeout(_slowReply);
        } catch (e) {
          if (ApiClient.shouldRetryTransientGetException(
            method,
            path,
            e,
            attempt,
          )) {
            await Future<void>.delayed(ApiClient._retryDelay);
            continue;
          }
          throw _noReply(method, path, e);
        }
        if (ApiClient.shouldRetryTransientGetStatus(
          method,
          path,
          res.statusCode,
          attempt,
        )) {
          await Future<void>.delayed(ApiClient._retryDelay);
          continue;
        }
        await _checkReply(res, method, path, sentCookie);
        if (!same()) throw _signedOut();
        onHeaders?.call(res.headers);
        final mime = (res.headers['content-type'] ?? 'application/octet-stream')
            .split(';')
            .first
            .trim()
            .toLowerCase();
        if (mime == 'text/html') throw const FormatException('text/html');
        final file = await _receive(res, method, path, same, onProgress);
        if (method != 'GET' && ApiClient._changesLedger(path)) {
          ledgerChanges.value++;
        }
        return (
          file: file,
          name: fileNameFrom(res.headers['content-disposition'], fallbackName),
          mime: mime,
        );
      } finally {
        client.close();
      }
    }
  }

  /// 上傳檔案。[field] 有值時用表單（multipart）加上 [fields]，沒有時整個內容就是檔案。
  ///
  /// 不會自己重送。沒有收到回應時丟出 `statusCode` 是 0 的 [ApiException]，
  /// 代表不確定伺服器有沒有做完。檔案由呼叫的人刪除。
  Future<dynamic> upload(
    String path,
    File file, {
    String? field,
    String? filename,
    Map<String, String> fields = const {},
    void Function(int sent, int total)? onProgress,
    Duration timeout = const Duration(minutes: 30),
  }) async {
    _ensureLedgerWritable(path);
    final headers = _headers(path: path);
    final sentCookie = _cookie;
    final same = _sameLogin();
    final int length;
    try {
      length = await file.length();
    } on FileSystemException {
      throw FileTrouble(trKey('uiAppFileUnreadable'));
    }
    if (!same()) throw _signedOut();
    final report = _paced<int>(onProgress);
    var sent = 0;
    final bytes = file.openRead().map((chunk) {
      sent += chunk.length;
      report(sent, length);
      return chunk;
    });
    final http.BaseRequest request;
    if (field == null) {
      request = _FileRequest(_uri(path), bytes, length);
    } else {
      request = http.MultipartRequest('POST', _uri(path))
        ..fields.addAll(fields)
        ..files.add(
          http.MultipartFile(
            field,
            bytes,
            length,
            filename: filename ?? file.uri.pathSegments.last,
          ),
        );
    }
    request.headers.addAll(headers);
    final client = _fileClient();
    final http.Response res;
    try {
      res = await Future(() async {
        if (!same()) throw _signedOut();
        return http.Response.fromStream(await client.send(request));
      }).timeout(timeout);
    } catch (e) {
      if (e is ApiException) rethrow;
      throw _noReply('POST', path, e);
    } finally {
      client.close();
    }
    await _checkReply(res, 'POST', path, sentCookie);
    if (!same()) throw _signedOut();
    if (ApiClient._changesLedger(path)) ledgerChanges.value++;
    return res.bodyBytes.isEmpty
        ? null
        : jsonDecode(utf8.decode(res.bodyBytes));
  }

  /// 把回應寫進暫存資料夾。沒有收完、換了人或存不下時，不留下半個檔案。
  Future<File> _receive(
    http.StreamedResponse res,
    String method,
    String path,
    bool Function() same,
    void Function(int received, int? total)? onProgress,
  ) async {
    // 壓縮過的長度和解開後不同，不能拿來比。
    final total = res.headers.containsKey('content-encoding')
        ? null
        : res.contentLength;
    final report = _paced<int?>(onProgress);
    File? file;
    try {
      file = File('${(await ExchangeFolder.newPlace()).path}/download');
      final out = await file.open(mode: FileMode.writeOnly);
      var received = 0;
      try {
        await for (final chunk in res.stream.timeout(_idle)) {
          if (!same()) throw _signedOut();
          await out.writeFrom(chunk);
          received += chunk.length;
          report(received, total);
        }
      } finally {
        await out.close();
      }
      if (!same()) throw _signedOut();
      if (total == null) report(received, received);
      if (total != null && received != total) {
        throw http.ClientException('只收到 $received / $total', res.request?.url);
      }
      return file;
    } catch (e) {
      if (file != null) await ExchangeFolder.remove(file);
      if (e is ApiException) rethrow;
      if (e is FileSystemException) {
        throw FileTrouble(trKey('uiAppFileNoRoom'));
      }
      throw _noReply(method, path, e);
    }
  }

  /// 不是 2xx 就丟出和其他端點一樣的錯誤。
  Future<void> _checkReply(
    http.BaseResponse res,
    String method,
    String path,
    String? sentCookie,
  ) async {
    final status = res.statusCode;
    if (status >= 200 && status < 300) return;
    if (status == 401) {
      await _sessionRejected(sentCookie);
      throw _signedOut();
    }
    Sentry.logger.warn(
      trKey('mobileLegacyApiRequestFailed'),
      attributes: {
        'http.method': SentryAttribute.string(method),
        'http.path': SentryAttribute.string(_logPath(path)),
        'http.status_code': SentryAttribute.int(status),
      },
    );
    if (method != 'GET' &&
        ApiClient._maybeSaved(status) &&
        ApiClient._changesLedger(path)) {
      ledgerChanges.value++;
    }
    http.Response full;
    try {
      full = res is http.StreamedResponse
          ? await http.Response.fromStream(res).timeout(ApiClient._timeout)
          : res as http.Response;
    } catch (_) {
      full = http.Response('', status); // 說明沒收完，狀態碼還是準的
    }
    throw _failure(full, path);
  }

  ApiException _noReply(String method, String path, Object error) {
    Sentry.logger.warn(
      trKey('mobileLegacyApiRequestConnectionFailed'),
      attributes: {
        'http.method': SentryAttribute.string(method),
        'http.path': SentryAttribute.string(_logPath(path)),
        'error.type': SentryAttribute.string(error.runtimeType.toString()),
      },
    );
    if (method != 'GET' && ApiClient._changesLedger(path)) {
      ledgerChanges.value++;
    }
    return ApiException(0, '無法連線到後端（$_baseUrl）：$error');
  }

  ApiException _signedOut() =>
      ApiException(401, trKey('mobileLegacyYourSessionExpiredSignInAgain'));

  /// 還是同一個人的登入。重新確認身分換過的登入也算同一個人。
  bool Function() _sameLogin() {
    final session = captureSession();
    return () =>
        session._generation == _loginCount && session._signedIn == isLoggedIn;
  }

  http.Client _fileClient() => SentryHttpClient(
    client:
        ApiClient.testClientFactory?.call() ??
        // 等回應可以很久，連不上要早點說。
        IOClient(HttpClient()..connectionTimeout = ApiClient._timeout),
  );
}

/// 等伺服器開始回答的上限。整站備份要先全部做好才會開始送。
const _slowReply = Duration(minutes: 10);

/// 下載時多久沒有收到任何內容就當成斷線。
const _idle = Duration(minutes: 1);

/// 進度最多每 100 毫秒說一次，最後一次一定會說。
void Function(int done, T total) _paced<T extends int?>(
  void Function(int done, T total)? listener,
) {
  final since = Stopwatch()..start();
  var first = true;
  return (done, total) {
    if (listener == null) return;
    if (!first && done != total && since.elapsedMilliseconds < 100) return;
    first = false;
    since.reset();
    listener(done, total);
  };
}

/// 整個內容就是檔案，不先讀進記憶體。
class _FileRequest extends http.BaseRequest {
  _FileRequest(Uri url, this._bytes, int length) : super('POST', url) {
    contentLength = length;
    headers['Content-Type'] = 'application/octet-stream';
  }

  final Stream<List<int>> _bytes;

  @override
  http.ByteStream finalize() {
    super.finalize();
    return http.ByteStream(_bytes);
  }
}
