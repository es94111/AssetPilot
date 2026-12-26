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
  /// [fallbackName] 是伺服器沒有說檔名時用的。[onProgress] 的 total 不知道時是 null。
  Future<DownloadedFile> download(
    String path, {
    String method = 'GET',
    Object? body,
    required String fallbackName,
    void Function(int received, int? total)? onProgress,
  }) => throw UnimplementedError();

  /// 上傳檔案。[field] 有值時用表單（multipart）加上 [fields]，沒有時整個內容就是檔案。
  Future<dynamic> upload(
    String path,
    File file, {
    String? field,
    String? filename,
    Map<String, String> fields = const {},
    void Function(int sent, int total)? onProgress,
    Duration timeout = const Duration(minutes: 30),
  }) => throw UnimplementedError();
}
