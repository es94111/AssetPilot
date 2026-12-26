// AI 工具、API 與 Webhook 的規則。數字和網頁的 tests/lib/connectSettings.test.ts 相同。
import 'package:assetpilot/api/connect_api.dart';
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/add/plain_error.dart';
import 'package:assetpilot/screens/settings/ai/read_tools.dart';
import 'package:assetpilot/screens/settings/api/token_scopes.dart';
import 'package:assetpilot/screens/settings/api/webhook_words.dart';
import 'package:assetpilot/screens/settings/connect/connect_words.dart';
import 'package:assetpilot/screens/settings/connect/expiry_field.dart';
import 'package:assetpilot/screens/settings/connect/secret_once.dart';
import 'package:flutter_test/flutter_test.dart';

import 'connect_fixture.dart';

/// 網頁測試的假伺服器：[lose] 是下一次新增會建好、但回應不見。
class _Server {
  _Server([this.rows = const []]);

  List<(String, String)> rows;
  Object? lose;
  bool blank = false;
  final log = <String>[];
  int _next = 0;

  late final once = SecretOnce<(String, String)>(
    list: () async => [...rows],
    idOf: (row) => row.$1,
    same: (row, body) => row.$2 == body['name'],
    post: (body) async {
      final id = 'n${++_next}';
      log.add('POST');
      rows = [...rows, (id, '${body['name']}')];
      if (lose case final error?) {
        lose = null;
        throw error;
      }
      if (blank) throw const FormatException();
      return 's-$id';
    },
    delete: (id) async {
      log.add('DELETE $id');
      rows = [...rows]..removeWhere((row) => row.$1 == id);
    },
  );
}

void main() {
  test('沒收到回應再試一次：拿不到內容的那個會刪掉，本來就有的同名權杖不動', () async {
    for (final lost in [ApiException(0, '連不上'), ApiException(502, 'bad')]) {
      final server = _Server([('old', '家裡')])..lose = lost;
      await expectLater(
        server.once.create({'name': '家裡'}),
        throwsA(
          isA<AddRefusal>().having((e) => e.message, '說明', contains('作廢')),
        ),
      );
      expect(server.rows, hasLength(2));
      // 改了名稱再送，也要刪掉剛才那一個。
      expect(await server.once.create({'name': '公司'}), 's-n2');
      expect([for (final row in server.rows) row.$1], ['old', 'n2']);
      expect(server.log, ['POST', 'DELETE n1', 'POST']);
      // 做成以後再建立一個同名的，剛才那一個不能被刪掉。
      await server.once.create({'name': '公司'});
      expect(server.rows, hasLength(3));
    }
  });

  test('回應裡沒有權杖不算成功；伺服器明確拒絕時不會刪任何東西', () async {
    final server = _Server()..blank = true;
    await expectLater(
      server.once.create({'name': '家裡'}),
      throwsA(isA<AddRefusal>()),
    );
    server.blank = false;
    await server.once.create({'name': '家裡'});
    expect(server.rows, hasLength(1));

    final full = _Server([('old', '家裡')])..lose = ApiException(400, '最多 20 個');
    await expectLater(
      full.once.create({'name': '家裡'}),
      throwsA(isA<ApiException>()),
    );
    await full.once.create({'name': '家裡'});
    expect(full.log.where((line) => line.startsWith('DELETE')), isEmpty);
  });

  test('沒送到的原因，狀態碼優先，再看伺服器的訊息', () {
    for (final (code, error, want) in [
      (302, '', 'uiApiHookWhyRedirect'),
      (401, 'HTTP 401', 'uiApiHookWhyRefused'),
      (404, 'HTTP 404', 'uiApiHookWhyMissing'),
      (408, '', 'uiApiHookWhySlow'),
      (422, '', 'uiApiHookWhyRejected'),
      (503, 'HTTP 503', 'uiApiHookWhyBroken'),
      (0, 'Webhook 請求逾時', 'uiApiHookWhySlow'),
      (0, 'x509: certificate has expired', 'uiApiHookWhyCertificate'),
      (0, 'connection refused', 'uiApiHookWhyUnreachable'),
      (0, '這個 Webhook 已停用', 'uiApiHookWhyStopped'),
      (0, '無法解密簽章密鑰', 'uiApiHookWhySecret'),
      (0, '', 'uiApiHookWhyUnreachable'),
    ]) {
      expect(hookReasonKey(code, error), want, reason: '$code $error');
    }
  });

  test('AI 工具的清單：最近用過的在前面，撤銷和到期的憑證不算連著', () {
    final links = aiLinks(
      [
        AiLink.fromConnection({
          'clientId': 'https://chatgpt.com/oauth/a.json',
          'clientName': 'ChatGPT',
          'allowCreate': true,
          'allowUpdateNote': false,
          'firstConnectedAt': '2026-01-01T00:00:00Z',
          'lastUsedAt': '2026-12-01T00:00:00Z',
        }),
      ],
      [
        for (final (id, name, status, created) in [
          ('c1', '桌機', 'active', '2026-12-20T00:00:00Z'),
          ('c2', '舊的', 'revoked', '2026-12-21T00:00:00Z'),
          ('c3', '到期', 'expired', '2026-12-21T00:00:00Z'),
        ])
          AiCredential.fromJson({
            'id': id,
            'name': name,
            'status': status,
            'createdAt': created,
            'lastUsedAt': null,
            'expiresAt': null,
          }),
      ],
    );
    expect([for (final link in links) link.name], ['桌機', 'ChatGPT']);
  });

  test('權限、事件與查詢工具的值和順序，和伺服器相同', () {
    // server/internal/apitoken 的 Scopes()。
    expect(
      [for (final (scope, _) in tokenScopes) scope],
      [
        'transactions:read', 'transactions:write', 'accounts:read', //
        'accounts:write', 'categories:read', 'categories:write',
        'invoices:read', 'invoices:write', 'invoices:sync',
        'invoices:settings:write', 'webhooks:manage', 'planning:read',
        'planning:write', 'activity:read', 'activity:write', 'recurring:write',
        'investments:read', 'investments:write', 'reports:read', 'rates:read',
        'rates:write', 'reconciliation:read', 'reconciliation:write',
        'batch:write', 'attachments:read', 'attachments:write', 'exports:read',
        'receipts:recognize',
      ],
    );
    expect(
      tokenReadScopes.length + tokenWriteScopes.length,
      tokenScopes.length,
    );
    // server/internal/mcpauth 的 ReadToolNames。
    expect(
      [for (final (tool, _) in readTools) tool],
      [
        'list_ledgers', 'list_transactions', 'get_transactions_summary', //
        'list_accounts', 'list_categories', 'list_budgets', 'list_recurring',
        'list_stock_holdings',
        'list_stock_transactions',
        'list_stock_dividends',
        'list_stock_recurring', 'get_stock_realized_pl',
        'get_credit_card_repayment_preview', 'list_credit_card_repayments',
        'list_tags', 'list_goals', 'list_repayment_plans',
      ],
    );
    // 勾選的先後不影響送出的順序。
    expect(toggleOption(['rates:read'], 'accounts:read', tokenScopes), [
      'accounts:read',
      'rates:read',
    ]);
    expect(toggleOption(['rates:read'], 'rates:read', tokenScopes), isEmpty);
  });

  test('時間與到期的說法', () async {
    await ConnectServer().install();
    DateTime t(String text) => DateTime.parse(text);
    expect(connectWhen(t('2026-12-24T01:05:00Z')), '今天 09:05');
    // 世界標準時間是昨天，台北已經是今天。
    expect(connectWhen(t('2026-12-23T16:30:00Z')), '今天 00:30');
    expect(connectWhen(t('2026-12-02T16:30:00Z')), '12/3 00:30');
    expect(connectWhen(t('2025-12-31T15:00:00Z')), '2025/12/31');
    ({String text, bool soon}) left(Duration time) =>
        expiryWords(now.add(time));
    expect(left(const Duration(days: 15)), (text: '2027/1/8 到期', soon: false));
    expect(left(const Duration(days: 14)), (text: '14 天後到期', soon: true));
    expect(left(const Duration(hours: 5)), (text: '今天到期', soon: true));
    expect(expiryWords(null), (text: '不會到期', soon: false));
  });

  test('期限換成到期時間：自己選日期時用到那天結束', () async {
    await ConnectServer().install();
    expect(
      Term.start(Period.days30).expiresAt,
      now.add(const Duration(days: 30)).toIso8601String(),
    );
    expect(Term.start(Period.none).expiresAt, isNull);
    final local = now.toLocal();
    final today = Term(Period.custom, local);
    expect(today.valid, isTrue);
    expect(
      DateTime.parse(today.expiresAt!).toLocal(),
      DateTime(local.year, local.month, local.day, 23, 59, 59),
    );
    expect(
      Term(Period.custom, local.subtract(const Duration(days: 1))).valid,
      isFalse,
    );
  });

  test('認得出伺服器整理過的網址', () {
    for (final (typed, saved, same) in [
      ('https://A.example.com', 'https://a.example.com/', true),
      ('https://a.example.com:443/x?k=1', 'https://a.example.com/x?k=1', true),
      ('https://例子.tw/hook', 'https://xn--fsqu00a.tw/hook', true),
      ('https://a.example.com/x', 'https://a.example.com/y', false),
      ('https://a.example.com/x', 'https://b.example.com/x', false),
    ]) {
      expect(sameHookUrl(typed, saved), same, reason: typed);
    }
  });
}
