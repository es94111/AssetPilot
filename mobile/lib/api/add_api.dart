import '../api_client.dart';

/// 記一筆用的端點。記帳本身的端點在 `ApiClient`。
extension AddApi on ApiClient {
  /// 以前這樣寫的帳記在哪些分類，最可能的在前面。智慧輔助關掉時是空的。
  Future<List<String>> categorySuggestions({
    required String type,
    required String note,
  }) async {
    final query = Uri(queryParameters: {'type': type, 'note': note}).query;
    final reply = await getMap('/api/transactions/suggestions?$query');
    return [
      if (reply['suggestions'] case final List<dynamic> rows)
        for (final row in rows)
          if (row case {'categoryId': final String id}) id,
    ];
  }
}
