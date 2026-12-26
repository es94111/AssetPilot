// 標籤頁測試用的假伺服器。規則照 server/internal/tags：全形半形、大小寫不同也算同名，
// 依名稱排序，刪除時一起拿掉交易上的標籤。
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/ledger_clock.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/tags/tag_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../ui/tx_fixture.dart';

export '../ui/tx_fixture.dart' show Json, TxServer, reply, tx;

Json tag(
  String id,
  String name, {
  int used = 0,
  String color = '#94a3b8',
  bool active = true,
}) => {
  'id': id,
  'name': name,
  'color': color,
  'isActive': active,
  'usageCount': used,
};

Json line(num expense, num income, int count, [Json more = const {}]) => {
  'expense': expense,
  'income': income,
  'count': count,
  ...more,
};

class TagsServer {
  TagsServer() {
    tx.override = _handle;
  }

  final tx = TxServer();
  List<Json> tags = [
    tag('work', '可報帳', used: 1234, color: '#279584'),
    tag('family', '家人', used: 30, color: '#b86713'),
    tag('japan', '日本旅行', used: 24),
    tag('old', '舊家裝修', active: false),
  ];
  Json stats = {
    'perTag': [
      line(2898, 0, 23, {'tagId': 'family'}),
      line(2356, 137000, 24, {'tagId': 'work'}),
      line(5880, 0, 24, {'tagId': 'japan'}),
    ],
    'combined': line(11134, 137000, 71),
    'crossAnalysis': [
      line(784, 0, 5, {'month': '2026-11', 'categoryId': 'lunch'}),
      line(300, 0, 2, {'month': '2026-12', 'categoryId': 'taxi'}),
      line(1200, 0, 1, {'month': '2026-12', 'categoryId': null}),
      line(0, 137000, 2, {'month': '2026-12', 'categoryId': 'salary'}),
    ],
    'mode': 'any',
    'note': '',
  };

  bool down = false;

  /// 這些路徑回 500。
  final broken = <String>{};

  /// 做完了但回應不見，例如 `POST /api/tags`。只發生一次。
  final lost = <String>{};

  /// 回應之前先做的事，例如別的裝置剛好改了。只發生一次。
  final meanwhile = <String, void Function()>{};

  Iterable<http.Request> to(String step) =>
      tx.requests.where((r) => '${r.method} ${r.url.path}' == step);
  List<Json> sent(String step) => [
    for (final r in to(step)) jsonDecode(r.body) as Json,
  ];
  Iterable<http.Request> get writes =>
      tx.requests.where((r) => r.method != 'GET');
  Map<String, String> get lastStats =>
      to('GET /api/tags/stats').last.url.queryParameters;

  Future<void> install({bool readOnly = false}) async {
    await tx.install(readOnly: readOnly);
    ConnectivityService.instance.isOnline.value = true;
    LedgerClock.reset();
    LedgerClock.overrideUtcNow = () => DateTime.utc(2026, 12, 24, 4);
    await LedgerClock.learn({'today': '2026-12-24', 'hour': 12});
    addTearDown(() {
      LedgerClock.overrideUtcNow = null;
      LedgerClock.reset();
    });
  }

  void edit(String id, Json change) => tags = [
    for (final row in tags) row['id'] == id ? {...row, ...change} : row,
  ];

  http.Response? _handle(http.Request request) {
    final path = request.url.path;
    final step = '${request.method} $path';
    if (down) throw const SocketException('Failed host lookup');
    meanwhile.remove(step)?.call();
    if (broken.contains(path)) return reply({'error': '內部錯誤'}, 500);
    if (path == '/api/tags/stats') return reply(stats);
    if (!path.startsWith('/api/tags')) return _others(request);
    final answer = _answer(request, path.split('/').last);
    if (lost.remove(step)) throw const SocketException('lost');
    return answer;
  }

  /// 交易清單不接受已經刪掉的標籤。
  http.Response? _others(http.Request request) {
    final ids = request.url.queryParameters['tagIds'] ?? '';
    if (request.method != 'GET' || ids.isEmpty) return null;
    return ids.split(',').every((id) => tags.any((t) => t['id'] == id))
        ? null
        : reply({'error': '標籤不存在或無權限', 'code': 'TagNotFound'}, 400);
  }

  http.Response _answer(http.Request request, String id) {
    if (request.method == 'GET') return reply(tags);
    if (request.method == 'DELETE') {
      if (!tags.any((t) => t['id'] == id)) return _gone;
      tags = [...tags.where((t) => t['id'] != id)];
      return reply({'ok': true, 'unlinked': 0});
    }
    final body = jsonDecode(request.body) as Json;
    final create = request.method == 'POST';
    if (!create && !tags.any((t) => t['id'] == id)) return _gone;
    final name = body['name'];
    if (name != null &&
        tags.any(
          (t) =>
              (create || t['id'] != id) &&
              tagNameKey('${t['name']}') == tagNameKey('$name'),
        )) {
      return reply({'error': '標籤名稱已存在', 'code': 'TagNameDuplicate'}, 409);
    }
    if (create) {
      final row = tag('n${tags.length}', '$name', color: '${body['color']}');
      tags = [...tags, row];
      return reply({...row}..remove('usageCount'), 201);
    }
    edit(id, body);
    return reply(tags.firstWhere((t) => t['id'] == id));
  }

  http.Response get _gone => reply({'error': '標籤不存在', 'code': 'NotFound'}, 404);
}
