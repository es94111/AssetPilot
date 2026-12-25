// 報表與行事曆測試共用的假伺服器：從一份帳目算出 /api/reports 與 /api/calendar，
// 欄位和規則照 asset_openapi.yaml。日期固定在 2026/12/24。
import 'package:http/http.dart' as http;

import '../plan/fixture.dart';

export '../plan/fixture.dart';

typedef Entry = ({
  String id,
  String date,
  String type,
  num amount,
  String category,
  String note,
});

String ymd(int year, int month, int day) {
  final date = DateTime.utc(year, month, day);
  return '${date.year}-${'${date.month}'.padLeft(2, '0')}-'
      '${'${date.day}'.padLeft(2, '0')}';
}

/// 十五個月的帳，到 2026/12/24 為止。
List<Entry> demoEntries() {
  final entries = <Entry>[];
  void add(
    String date,
    num amount,
    String category, [
    String note = '',
    String type = 'expense',
  ]) {
    if (date.compareTo('2026-12-24') > 0) return;
    entries.add((
      id: 'e${entries.length}',
      date: date,
      type: type,
      amount: amount,
      category: category,
      note: note,
    ));
  }

  for (var i = 0; i < 15; i++) {
    final month = 10 + i;
    String on(int day) => ymd(2025, month, day);
    add(on(5), i < 14 ? 15800 : 17800, 'rent', '房租');
    add(on(5), 68500, 'salary', '十二月薪水', 'income');
    add(on(8), 1200, 'gym', '健身房');
    add(on(10), 599, 'phone', '電話費');
    add(on(15), 390, 'stream', '影音訂閱');
    add(on(18), 900 + i * 173 % 2100, 'shop', '生活用品');
    if (i.isEven) add(on(22), 460, 'health', '診所');
    if (i == 14) add(on(2), 1880, 'course', '線上課程');
    if (i == 14) add(on(12), 640, 'other', '禮物');
    final days = DateTime.utc(2025, month + 1, 0).day;
    for (var day = 1; day <= days; day++) {
      add(on(day), 170 + (day * 37 + i * 53) % 230, 'out', '午餐');
      if (day % 7 == 3) add(on(day), 380 + day * 9, 'food', '全聯');
      if (day % 3 == 1) add(on(day), 45 + day * 11 % 90, 'move', '捷運');
    }
  }
  return entries;
}

class ReportServer extends PlanServer {
  ReportServer([List<Entry>? entries]) : entries = entries ?? demoEntries();

  static const today = '2026-12-24';
  List<Entry> entries;

  /// 舊的伺服器：看不懂 `compare=1`，回應沒有 `comparison`。
  bool old = false;

  @override
  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    final own = path == '/api/reports';
    if (!own || down || broken.contains(path) || others.containsKey(path)) {
      return super.handle(request);
    }
    requests.add(request);
    final query = request.url.queryParameters;
    return reply({
      ...report(query['type'] ?? 'expense', query['from']!, query['to']!),
      if (query['compare'] == '1' && !old)
        'comparison': _comparison(query['type']!, query['from']!, query['to']!),
    });
  }

  Json report(String type, String from, String to) {
    final daily = <String, num>{}, monthly = <String, num>{};
    final names = <String, num>{};
    final byCategory = <String, num>{};
    num total = 0;
    for (final e in entries) {
      if (e.type != type || e.date.compareTo(from) < 0) continue;
      if (e.date.compareTo(to) > 0) continue;
      total += e.amount;
      daily[e.date] = (daily[e.date] ?? 0) + e.amount;
      final month = e.date.substring(0, 7);
      monthly[month] = (monthly[month] ?? 0) + e.amount;
      byCategory[e.category] = (byCategory[e.category] ?? 0) + e.amount;
    }
    final nodes = [
      for (final MapEntry(key: id, value: total) in byCategory.entries)
        _node(id, total),
    ];
    for (final node in nodes) {
      names['${node['name']}'] = node['total'] as num;
    }
    return {
      'categoryBreakdown': nodes,
      'catMap': names,
      'dailyMap': daily,
      'monthlyMap': monthly,
      'periodStart': from,
      'periodEnd': to,
      'total': total,
      'currency': {
        'baseCurrency': 'TWD',
        'rateToBase': '1',
        'source': 'identity',
        'fetchedAt': null,
      },
      'availableCurrencies': ['TWD'],
    };
  }

  /// 直接記在父分類的那一列，`categoryId` 是 null。
  Json _node(String id, num total) {
    if (id.isEmpty) {
      return {
        'categoryId': null,
        'name': '未分類',
        'color': '#94a3b8',
        'parentId': '__uncategorized__',
        'parentName': '未分類',
        'parentColor': '#94a3b8',
        'total': total,
        'isOtherGroup': true,
      };
    }
    final own = categories.firstWhere((c) => c['id'] == id);
    final parent = own['parentId'] == ''
        ? own
        : categories.firstWhere((c) => c['id'] == own['parentId']);
    final direct = identical(own, parent);
    return {
      'categoryId': direct ? null : id,
      'name': direct ? '（其他）' : own['name'],
      'color': own['color'],
      'parentId': parent['id'],
      'parentName': parent['name'],
      'parentColor': parent['color'],
      'total': total,
      'isOtherGroup': direct,
    };
  }

  /// 和伺服器的 `compareWindow` 相同。
  Json? _comparison(String type, String from, String to) {
    if (from.compareTo(today) > 0) return null;
    final start = DateTime.parse('${from}T00:00:00Z');
    final last = DateTime.parse('${to}T00:00:00Z');
    final now = DateTime.parse('${today}T00:00:00Z');
    final end = now.isBefore(last) ? now : last;
    final monthEnd = last.add(const Duration(days: 1)).day == 1;
    var back = (last.year - start.year) * 12 + last.month - start.month + 1;
    String before, until;
    final months =
        start.day == 1 &&
        (back == 1 ||
            (start.month == 1 && start.year == last.year) ||
            monthEnd);
    if (months) {
      if (back > 1 && start.month == 1 && start.year == last.year) back = 12;
      final final_ = DateTime.utc(end.year, end.month - back + 1, 0);
      final finished = monthEnd && now.isAfter(last);
      final day = !finished && end.day < final_.day ? end.day : final_.day;
      before = ymd(start.year, start.month - back, 1);
      until = ymd(final_.year, final_.month, day);
    } else {
      final days = end.difference(start).inDays + 1;
      before = ymd(start.year, start.month, start.day - days);
      until = ymd(start.year, start.month, start.day - 1);
    }
    final any = entries.any(
      (e) => e.date.compareTo(before) >= 0 && e.date.compareTo(until) <= 0,
    );
    if (!any) return null;
    final previous = report(type, before, until);
    return {
      'from': before,
      'to': until,
      'through': ymd(end.year, end.month, end.day),
      'total': previous['total'],
      'categories': previous['categoryBreakdown'],
    };
  }
}
