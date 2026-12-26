import '../api_client.dart';

/// 報表、年度月表、投資績效用的端點。
extension InsightApi on ApiClient {
  static String _query(Map<String, String> values) =>
      Uri(queryParameters: values).query;

  static Map<String, String> _report(
    String type,
    String from,
    String to,
    String currency,
  ) => {'type': type, 'from': from, 'to': to, 'baseCurrency': currency};

  /// 一段期間的收入或支出，金額換算成 [currency]。[compare] 加上和前一段的比較。
  Future<Map<String, dynamic>> reportIn({
    required String type,
    required String from,
    required String to,
    required String currency,
    bool compare = false,
  }) => getMap(
    '/api/reports?${_query({..._report(type, from, to, currency), if (compare) 'compare': '1'})}',
  );

  /// 各分類合計的 CSV。內容與檔名都由伺服器決定，和網頁相同。
  Future<DownloadedFile> exportReport({
    required String type,
    required String from,
    required String to,
    required String currency,
  }) => download(
    '/api/reports/export?${_query(_report(type, from, to, currency))}',
    fallbackName: 'reports.csv',
  );

  /// 年度月表。一律是登入者本人的個人帳本，所以不帶目前選的帳本。
  Future<Map<String, dynamic>> infoBoard() async {
    final reply = await inLedger(
      '',
      () => getMap('/api/reports?include=infoBoard'),
    );
    return (reply['infoBoard'] as Map).cast<String, dynamic>();
  }

  static Map<String, String> _performance(
    String market,
    String from,
    String to,
    String currency,
  ) => {
    'market': market,
    'from': from,
    'to': to,
    if (currency.isNotEmpty) 'baseCurrency': currency,
  };

  /// 投資績效。伺服器要先查每一檔的歷史股價，第一次會比較久。
  Future<dynamic> stockPerformance({
    required String market,
    required String from,
    required String to,
    String currency = '',
  }) => request(
    'GET',
    '/api/stock-performance?${_query(_performance(market, from, to, currency))}',
    timeout: const Duration(seconds: 60),
  );

  /// [format] 是 `csv` 或 `xlsx`。
  Future<DownloadedFile> exportPerformance({
    required String market,
    required String from,
    required String to,
    String currency = '',
    required String format,
  }) => download(
    '/api/stock-performance?${_query({..._performance(market, from, to, currency), 'format': format})}',
    fallbackName: 'stock-performance-$market.$format',
  );
}
