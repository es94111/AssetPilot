import '../api_client.dart';

/// 只顯示一次的權杖或密鑰，以及管理它們的端點。這些都屬於使用者本人，和目前的帳本無關。
extension ConnectApi on ApiClient {
  Future<List<ApiToken>> apiTokens() async =>
      _rows(await getMap(_tokens), 'tokens', ApiToken.fromJson);

  /// 回傳權杖原文，只有這一次看得到。
  Future<String> createApiToken(Map<String, Object?> body) async =>
      _secret(await request('POST', _tokens, body: body), 'secret');

  Future<void> editApiToken(String id, Map<String, Object?> patch) async =>
      _done(await request('PATCH', _at(_tokens, id), body: patch));

  Future<void> revokeApiToken(String id) async =>
      _done(await request('DELETE', _at(_tokens, id)));

  Future<List<Webhook>> webhooks() async =>
      _rows(await getMap(_hooks), 'subscriptions', Webhook.fromJson);

  /// 回傳簽章密鑰，只有這一次看得到。
  Future<String> createWebhook(Map<String, Object?> body) async =>
      _secret(await request('POST', _hooks, body: body), 'secret');

  Future<void> editWebhook(String id, Map<String, Object?> patch) async =>
      _done(await request('PATCH', _at(_hooks, id), body: patch));

  Future<void> deleteWebhook(String id) async =>
      _done(await request('DELETE', _at(_hooks, id)));

  /// 最近送出的 20 筆，新的在前面。
  Future<List<WebhookDelivery>> webhookDeliveries(String id) async => _rows(
    await getMap(
      '$_hooks/deliveries?subscriptionId=${Uri.encodeComponent(id)}&limit=20',
    ),
    'deliveries',
    WebhookDelivery.fromJson,
  );

  Future<List<AiLink>> aiConnections() async =>
      _rows(await getMap(_connections), 'connections', AiLink.fromConnection);

  Future<List<AiCredential>> aiCredentials() async =>
      _rows(await getMap(_credentials), 'credentials', AiCredential.fromJson);

  /// 回傳憑證原文，只有這一次看得到。
  Future<String> createAiCredential(Map<String, Object?> body) async =>
      _secret(await request('POST', _credentials, body: body), 'token');

  Future<void> revokeAiCredential(String id) async =>
      _done(await request('DELETE', _at(_credentials, id)));

  Future<void> editAiLink(AiLink link, Map<String, Object?> patch) async =>
      _done(await request('PATCH', _linkPath(link), body: patch));

  Future<void> cutAiLink(AiLink link) async =>
      _done(await request('DELETE', _linkPath(link)));
}

const _tokens = '/api/user/api-tokens';
const _hooks = '/api/user/webhooks';
const _connections = '/api/user/mcp-oauth-connections';
const _credentials = '/api/user/mcp-credentials';

/// 識別碼可能是一整個網址，要先編碼才能放進路徑。
String _at(String path, String id) => '$path/${Uri.encodeComponent(id)}';

String _linkPath(AiLink link) =>
    _at(link.oauth ? _connections : _credentials, link.id);

/// 200 但內容看不懂，例如中間的代理回了網頁，就是不知道有沒有做好。
/// 訊息不能帶內容，裡面可能有密鑰。
const _unclear = FormatException('unclear reply');

void _done(Object? reply) {
  if (reply is! Map || reply.isEmpty) throw _unclear;
}

String _secret(Object? reply, String key) {
  final value = reply is Map ? reply[key] : null;
  if (value is! String || value.isEmpty) throw _unclear;
  return value;
}

/// 一筆都沒有時，伺服器給的是 null。
List<T> _rows<T>(
  Map<String, dynamic> reply,
  String key,
  T Function(Map<String, dynamic> json) read,
) {
  if (!reply.containsKey(key)) throw _unclear;
  return [
    for (final row in reply[key] as List? ?? const [])
      read((row as Map).cast<String, dynamic>()),
  ];
}

DateTime? _time(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

/// 一定會有的時間。讀不懂時排在最舊，不讓整頁打不開。
DateTime _since(Object? value) =>
    _time(value) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

List<String> _texts(Object? value) => [
  for (final item in value as List? ?? const []) '$item',
];

/// 一組權杖或憑證還能不能用。
enum KeyStatus {
  active,
  expired,
  revoked;

  static KeyStatus of(Object? value) => switch (value) {
    'active' => active,
    'expired' => expired,
    _ => revoked,
  };
}

/// 給人自己的程式用的鑰匙：API 權杖或 AI 工具的個人憑證。
abstract interface class AccessKey {
  String get id;
  String get name;
  KeyStatus get status;
  DateTime? get lastUsedAt;
  DateTime? get expiresAt;
}

class ApiToken implements AccessKey {
  ApiToken.fromJson(Map<String, dynamic> json)
    : id = '${json['id']}',
      name = '${json['name']}',
      status = KeyStatus.of(json['status']),
      scopes = _texts(json['scopes']),
      prefix = '${json['prefix'] ?? ''}',
      createdAt = _since(json['createdAt']),
      lastUsedAt = _time(json['lastUsedAt']),
      expiresAt = _time(json['expiresAt']);

  @override
  final String id, name;
  @override
  final KeyStatus status;
  final List<String> scopes;

  /// 開頭幾個字，用來認出是哪一個。
  final String prefix;
  final DateTime createdAt;
  @override
  final DateTime? lastUsedAt, expiresAt;
}

class Webhook {
  Webhook.fromJson(Map<String, dynamic> json)
    : id = '${json['id']}',
      url = '${json['url']}',
      events = _texts(json['events']),
      active = json['active'] == true,
      lastSuccessAt = _time(json['lastSuccessAt']),
      lastFailureAt = _time(json['lastFailureAt']);

  final String id, url;
  final List<String> events;
  final bool active;
  final DateTime? lastSuccessAt, lastFailureAt;

  /// 只寫網域和路徑，前面的 https:// 每個都一樣。
  String get shortUrl =>
      url.replaceFirst(RegExp('^https://'), '').replaceFirst(RegExp(r'/$'), '');

  /// 最近一次沒有送到。
  bool get failing {
    final (good, bad) = (lastSuccessAt, lastFailureAt);
    return bad != null && (good == null || bad.isAfter(good));
  }
}

enum DeliveryStatus { success, failed, pending }

class WebhookDelivery {
  WebhookDelivery.fromJson(Map<String, dynamic> json)
    : id = '${json['id']}',
      event = '${json['eventType']}',
      status = switch (json['status']) {
        'success' => DeliveryStatus.success,
        'failed' => DeliveryStatus.failed,
        _ => DeliveryStatus.pending,
      },
      attempts = (json['attempts'] as num? ?? 0).toInt(),
      statusCode = (json['lastStatusCode'] as num? ?? 0).toInt(),
      error = '${json['lastError'] ?? ''}',
      at =
          _time(json['deliveredAt']) ??
          _time(json['updatedAt']) ??
          _since(json['createdAt']);

  final String id, event;
  final DeliveryStatus status;
  final int attempts;

  /// 對方回的 HTTP 狀態，沒有收到回應時是 0。
  final int statusCode;

  /// 伺服器記下的原始訊息。
  final String error;
  final DateTime at;
}

class AiCredential implements AccessKey {
  AiCredential.fromJson(Map<String, dynamic> json)
    : id = '${json['id']}',
      name = '${json['name']}',
      status = KeyStatus.of(json['status']),
      lastUsedAt = _time(json['lastUsedAt']),
      expiresAt = _time(json['expiresAt']),
      link = AiLink._(
        json,
        oauth: false,
        id: '${json['id']}',
        name: '${json['name']}',
        since: _since(json['createdAt']),
      );

  @override
  final String id, name;
  @override
  final KeyStatus status;
  @override
  final DateTime? lastUsedAt, expiresAt;

  /// 還有效時，和用登入連上的工具列在一起。
  final AiLink link;
}

/// 一個連得到這裡的 AI 工具：在 ChatGPT、Claude 按同意的（[oauth]），或自己貼憑證的。
class AiLink {
  AiLink._(
    Map<String, dynamic> json, {
    required this.oauth,
    required this.id,
    required this.name,
    required this.since,
  }) : readTools = json['readTools'] == null ? null : _texts(json['readTools']),
       allowCreate = json['allowCreate'] == true,
       allowUpdateNote = json['allowUpdateNote'] == true,
       lastUsedAt = _time(json['lastUsedAt']),
       expiresAt = _time(json['expiresAt']);

  factory AiLink.fromConnection(Map<String, dynamic> json) {
    final id = '${json['clientId']}';
    final name = '${json['clientName'] ?? ''}';
    return AiLink._(
      json,
      oauth: true,
      id: id,
      name: name.isEmpty ? id : name,
      since: _since(json['firstConnectedAt']),
    );
  }

  final bool oauth;
  final String id, name;

  /// 可以用的查詢。沒有設定過時是 null，全部都能用。
  final List<String>? readTools;
  final bool allowCreate, allowUpdateNote;
  final DateTime since;
  final DateTime? lastUsedAt, expiresAt;

  bool same(AiLink other) => oauth == other.oauth && id == other.id;
}

/// 兩種合成一張清單，最近用過的在前面。已撤銷、已到期的憑證不算連著。
List<AiLink> aiLinks(List<AiLink> connections, List<AiCredential> credentials) {
  DateTime used(AiLink link) => link.lastUsedAt ?? link.since;
  return [
    ...connections,
    for (final item in credentials)
      if (item.status == KeyStatus.active) item.link,
  ]..sort((a, b) => used(b).compareTo(used(a)));
}
