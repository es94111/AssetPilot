import '../api_client.dart';

/// 股票交易整批刪除用的端點，其他的在 `ApiClient`。
extension StocksApi on ApiClient {
  /// 全部的買賣。回應不是清單時當成沒讀到，不能當成一筆都沒有，否則會以為
  /// 要刪的都已經刪掉了。
  Future<List<dynamic>> allStockTrades() async =>
      switch (await request('GET', '/api/stock-transactions')) {
        final List<dynamic> rows => rows,
        _ => throw const FormatException('stock-transactions'),
      };

  /// 整批刪除，有一筆不能刪就全部都不刪。回傳刪掉幾筆，已經不在的不算。
  Future<int> deleteStockTrades(List<String> ids) async =>
      switch (await request(
        'POST',
        '/api/stock-transactions/batch-delete',
        body: {'ids': ids},
      )) {
        {'deleted': final int count} => count,
        _ => throw const FormatException('batch-delete'),
      };
}
