import '../api_client.dart';

/// 固定收支的補記。清單、新增、修改在 `ApiClient`。
extension RecurringApi on ApiClient {
  /// 把到今天為止還沒記的都補進帳上，回傳伺服器說這次補了幾筆。
  ///
  /// 伺服器記得每一筆固定收支記到哪一期，同一期不會記兩次，所以可以再送一次。
  Future<int> processRecurring() async {
    final reply = await request('POST', '/api/recurring/process');
    if (reply case {'generated': final num count}) return count.toInt();
    // 中間的代理也會回 200，那不是伺服器說做完了。
    throw const FormatException('/api/recurring/process');
  }
}
