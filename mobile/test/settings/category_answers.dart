// 假伺服器的分類部分：新增、修改、排序，有交易的不讓刪。
import 'package:http/http.dart' as http;

import 'settings_fixture.dart';

extension CategoryAnswers on SettingsServer {
  http.Response answerCategory(http.Request request, String path, Json body) {
    final step = '${request.method} $path';
    if (step == 'GET /api/categories') {
      final counted = request.url.queryParameters['usage'] == '1' && !old;
      return reply([
        for (final row in categories)
          {...row}..removeWhere((key, _) => !counted && key.startsWith('used')),
      ]);
    }
    if (step == 'POST /api/categories') {
      final row = category(
        'c${categories.length}',
        '${body['name']}',
        parent: '${body['parentId'] ?? ''}',
        type: '${body['type']}',
        color: '${body['color']}',
      );
      categories = [...categories, row];
      return reply({'id': row['id']});
    }
    if (step == 'POST /api/categories/reorder') {
      final order = [for (final i in body['items'] as List) i['id']];
      final moved = [
        for (final id in order) categories.firstWhere((c) => c['id'] == id),
      ];
      categories = [
        for (final c in categories)
          order.contains(c['id']) ? moved.removeAt(0) : c,
      ];
      return reply({'ok': true, 'updated': order.length});
    }
    if (step == 'POST /api/categories/restore-defaults') {
      categories = demoCategories();
      return reply({'ok': true, 'restored': categories.length});
    }
    final id = path.split('/').last;
    if (!categories.any((c) => c['id'] == id)) {
      return reply({'error': '分類不存在或無權限', 'code': 'NotFound'}, 404);
    }
    if (request.method == 'PUT') {
      categories = [
        for (final c in categories) c['id'] == id ? {...c, ...body} : c,
      ];
      return reply({'ok': true, 'id': id});
    }
    final going = {
      id,
      for (final c in categories)
        if (c['parentId'] == id) c['id'],
    };
    if (transactions.any((t) => going.contains(t['categoryId']))) {
      return reply({'error': '此子分類已有交易紀錄，不可刪除'}, 400);
    }
    categories = [
      for (final c in categories)
        if (!going.contains(c['id'])) c,
    ];
    return reply({'ok': true, 'deletedIds': going.toList()});
  }
}
