// 行事曆測試用的假伺服器：從同一份帳目、固定收支、股利算出 /api/calendar，欄位、
// 排序與範圍照 server/internal/calendar 與 usertime/calendar.go。
import 'package:http/http.dart' as http;

import '../reports/report_fixture.dart';

export '../reports/report_fixture.dart';

/// 帳戶只給名稱，行事曆不需要編號。
const _accounts = {'rent': '薪轉戶', 'salary': '薪轉戶', 'phone': '薪轉戶'};

typedef Planned = ({
  String id,
  String date,
  String type,
  num amount,
  String currency,
  String note,
  String category,
  String frequency,
});

Planned planned(
  String id,
  String date,
  num amount, {
  String type = 'expense',
  String currency = 'TWD',
  String note = '',
  String category = 'gym',
  String frequency = 'monthly',
}) => (
  id: id,
  date: date,
  type: type,
  amount: amount,
  currency: currency,
  note: note,
  category: category,
  frequency: frequency,
);

Json dividend(
  String id,
  String date, {
  num cash = 0,
  num shares = 0,
  String? symbol = '0050',
  String? name = '元大台灣50',
  String note = '',
}) => {
  'id': 'dividend:$id',
  'date': date,
  'kind': 'dividend',
  'type': 'dividend',
  'note': note,
  'currency': 'TWD',
  'stockSymbol': symbol,
  'stockName': name,
  'cashDividend': cash,
  'stockDividendShares': shares,
};

class CalendarServer extends ReportServer {
  CalendarServer([super.entries]);

  List<Planned> schedule = [
    planned('r2', '2026-12-28', 1200, note: '健身房'),
    planned('r3', '2027-01-05', 17800, note: '房租', category: 'rent'),
    planned('r4', '2027-01-05', 68500, type: 'income', category: 'salary'),
  ];
  List<Json> dividends = [
    dividend('d1', '2026-12-18', cash: 5400, note: '第四季'),
  ];

  /// 舊的伺服器：看不懂 `weekStart`，一週從星期日開始。
  bool sunday = false;

  String _name(String id) =>
      '${categories.firstWhere((c) => c['id'] == id, orElse: () => {'name': ''})['name']}';

  @override
  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    if (down || broken.contains(path) || others.containsKey(path)) {
      return super.handle(request);
    }
    if (path == '/api/calendar') {
      requests.add(request);
      final query = request.url.queryParameters;
      return reply(
        calendar(
          query['date']!,
          query['view']!,
          monday: !sunday && query['weekStart'] == 'monday',
        ),
      );
    }
    if (path.startsWith('/api/transactions/')) {
      requests.add(request);
      final id = path.split('/').last;
      final found = entries.where((e) => e.id == id).firstOrNull;
      return found == null
          ? reply({'error': '找不到這筆交易'}, 404)
          : reply(_transaction(found));
    }
    return super.handle(request);
  }

  Json _transaction(Entry entry) => {
    'id': entry.id,
    'type': entry.type,
    'date': entry.date,
    'amount': entry.amount,
    'originalAmount': entry.amount,
    'currency': 'TWD',
    'fxRate': '1',
    'categoryId': entry.category,
    'accountId': 'bank',
    'toAccountId': '',
    'note': entry.note,
    'linkedId': '',
    'linkedInvoice': null,
    'attachmentCount': 0,
    'tags': <Object>[],
    'updatedAt': 1000,
    'createdAt': 1000,
  };

  Json calendar(String date, String view, {bool monday = true}) {
    final anchor = DateTime.parse('${date}T00:00:00Z');
    final first = view == 'month'
        ? DateTime.utc(anchor.year, anchor.month)
        : anchor;
    final back = monday ? first.weekday - 1 : first.weekday % 7;
    final from = ymd(first.year, first.month, first.day - back);
    final to = ymd(
      first.year,
      first.month,
      first.day - back + (view == 'month' ? 41 : 6),
    );
    bool within(String day) =>
        day.compareTo(from) >= 0 && day.compareTo(to) <= 0;
    final totals = <String, Json>{};
    for (final e in entries.where((e) => within(e.date))) {
      if (e.type != 'expense' && e.type != 'income') continue;
      final day = totals[e.date] ??= {'income': 0, 'expense': 0};
      day[e.type] = (day[e.type] as num) + e.amount;
    }
    final events = <Json>[
      for (final e in entries.where((e) => within(e.date)))
        {
          'id': 'transaction:${e.id}',
          'date': e.date,
          'kind': 'transaction',
          'type': e.type,
          'note': e.note,
          'currency': 'TWD',
          'amount': e.amount,
          'categoryName': e.category.isEmpty ? null : _name(e.category),
          'accountName': _accounts[e.category] ?? '現金回饋卡',
        },
      for (final e in dividends)
        if (within('${e['date']}')) e,
      for (final e in schedule.where((e) => within(e.date)))
        {
          'id': 'recurring:${e.id}:${e.date}',
          'date': e.date,
          'kind': 'recurring',
          'type': e.type,
          'note': e.note,
          'currency': e.currency,
          'amount': e.amount,
          'categoryName': _name(e.category),
          'accountName': '薪轉戶',
          'frequency': e.frequency,
        },
    ];
    String order(Json e) => '${e['date']} ${e['kind']} ${e['id']}';
    events.sort((a, b) => order(a).compareTo(order(b)));
    return {
      'anchor': date,
      'view': view,
      'range': {'from': from, 'to': to},
      'timezone': 'Asia/Taipei',
      'today': ReportServer.today,
      'events': events,
      'dailyTotals': totals,
    };
  }
}
