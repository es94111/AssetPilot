import '../api_client.dart';

/// 標籤的端點。清單 `tags()` 在 `ApiClient`。
extension TagsApi on ApiClient {
  Future<void> addTag(Map<String, dynamic> body) =>
      request('POST', '/api/tags', body: body);

  /// 只改 [body] 裡有的欄位。
  Future<void> updateTag(String id, Map<String, dynamic> body) =>
      request('PUT', '/api/tags/${Uri.encodeComponent(id)}', body: body);

  Future<void> deleteTag(String id) =>
      request('DELETE', '/api/tags/${Uri.encodeComponent(id)}');

  /// [query] 來自 `statsQuery`。
  Future<Map<String, dynamic>> tagStats(String query) =>
      getMap('/api/tags/stats?$query');
}
