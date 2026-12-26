import '../api_client.dart';

/// 交易清單的一頁。`pages` 至少是 1。
typedef TransactionPage = ({
  List<dynamic> items,
  int page,
  int pages,
  int total,
  Object? summary,
});

extension TransactionListApi on ApiClient {
  /// [query] 來自 `TxFilter.query`。[page] 超出範圍時改給最後一頁：
  /// 讀到一半有人刪了交易，最後幾筆會移到前面那一頁。
  Future<TransactionPage> transactionPage(
    Map<String, String> query, {
    required int page,
    required int limit,
  }) async {
    for (var wanted = page; ;) {
      final params = Uri(
        queryParameters: {...query, 'limit': '$limit', 'page': '$wanted'},
      ).query;
      final reply = await request('GET', '/api/transactions?$params');
      if (reply is List) {
        return (
          items: reply,
          page: 1,
          pages: 1,
          total: reply.length,
          summary: null,
        );
      }
      final items = reply['data'] as List;
      final pages = (reply['totalPages'] as num?)?.toInt() ?? 1;
      final last = pages < 1 ? 1 : pages;
      if (wanted <= last) {
        return (
          items: items,
          page: wanted,
          pages: last,
          total: (reply['total'] as num?)?.toInt() ?? items.length,
          summary: reply['summary'],
        );
      }
      wanted = last;
    }
  }
}
