import '../api_client.dart';

/// 打開過網頁版通知的一個瀏覽器。
typedef PushBrowser = ({
  String id,
  String agent,
  num createdAt,

  /// 還沒收到過時是空的。
  num? lastAt,

  /// 送了好幾次都送不到，伺服器先停下來。
  bool stopped,
});

/// 收通知的瀏覽器。這支手機的在 `ApiClient.pushDevice`。
extension PushApi on ApiClient {
  /// 新打開的在前。網站沒有開放瀏覽器的通知時是 null。
  ///
  /// 伺服器只列得出瀏覽器，別支手機的 App 不在裡面。
  Future<List<PushBrowser>?> pushBrowsers() async {
    final [site, list] = await Future.wait([
      getMap('/api/push/public-key'),
      getMap('/api/push/subscriptions'),
    ]);
    if (site['enabled'] != true || '${site['publicKey'] ?? ''}'.isEmpty) {
      return null;
    }
    if (list['subscriptions'] case final List rows) {
      return [
        for (final row in rows.cast<Map>())
          (
            id: '${row['id']}',
            agent: '${row['userAgent'] ?? ''}',
            createdAt: row['createdAt'] as num? ?? 0,
            lastAt: row['lastSuccessAt'] as num?,
            stopped: row['disabled'] == true,
          ),
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    throw const FormatException('/api/push/subscriptions');
  }

  Future<void> removePushBrowser(String id) async => _done(
    await request(
      'DELETE',
      '/api/push/subscriptions/${Uri.encodeComponent(id)}',
    ),
  );

  /// 傳一則測試通知到每一個瀏覽器，回傳送到幾個。
  Future<int> testPushBrowsers() async {
    final reply = _done(
      await request(
        'POST',
        '/api/push/test',
        timeout: const Duration(seconds: 30),
      ),
    );
    return (reply['delivered'] as num? ?? 0).toInt();
  }

  /// 中間的代理也會回 200，要伺服器說做好了才算。
  Map _done(Object? reply) => reply is Map && reply['ok'] == true
      ? reply
      : throw const FormatException('/api/push');
}
