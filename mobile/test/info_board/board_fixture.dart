// 年度月表測試用的假回應。
import 'package:http/http.dart' as http;

import '../plan/fixture.dart';

export '../plan/fixture.dart';

List<num> months(List<num> values) => [
  ...values,
  for (var i = values.length; i < 12; i++) 0,
];

Json section(String tone, List<Json> rows) => {
  'title': tone,
  'totalLabel': tone,
  'totalMode': 'sum',
  'tone': tone,
  'rows': rows,
};

Json row(String group, String item, List<num> values) => {
  'group': group,
  'item': item,
  'values': months(values),
};

/// 和網頁 `tests/lib/fullMoonInfoBoard.test.ts` 同一組數字。
Json webBoard() => {
  'year': 2026,
  'visibleThroughMonthIndex': 2,
  'hasRecordedData': true,
  'incompleteMonths': [0],
  'pricesPending': false,
  'sections': [
    section('asset', [
      row('銀行', '薪轉戶', [1000, 1500, 1200]),
      row('銀行', '預備金', [500, 500, 500]),
    ]),
    section('income', [
      row('薪資', '月薪', [900, 0, 1000]),
      row('', '現金股利', [100, 0, 0]),
    ]),
    section('debt', [
      row('信用卡', '現金回饋卡', [300, 200, 100]),
    ]),
    section('expense', [
      row('餐飲', '午餐', [300, 100, 200]),
      row('', '餐飲', [0, 0, 200]),
      row('投資', '基金', [200, 0, 0]),
    ]),
  ],
};

/// 一整年，數字和示範帳本差不多大。
Json demoBoard() {
  List<num> year(num base, num swing, [num grow = 0]) => [
    for (var i = 0; i < 12; i++) base + (i * 37 % 11) / 11 * swing + grow * i,
  ].map((v) => v.round()).toList();
  return {
    'year': 2026,
    'visibleThroughMonthIndex': 11,
    'hasRecordedData': true,
    'incompleteMonths': <int>[],
    'pricesPending': false,
    'missingRates': <String>[],
    'unpricedStocks': 0,
    'sections': [
      section('asset', [
        row('現金', '錢包', year(14000, 3000, 2400)),
        row('現金', '家用', year(2000, 400)),
        row('銀行', '薪轉戶', year(480000, 9000, 14000)),
        row('銀行', '預備金', year(320000, 0, 6000)),
        row('虛擬錢包', '行動支付', year(1400, 900, 800)),
        row('帳戶', '證券交割戶', year(100300, 0, 12000)),
        row('投資', '2330 台積電', year(330000, 90000, 52000)),
        row('投資', '0050 元大台灣50', year(149000, 20000, 9000)),
      ]),
      section('income', [
        row('薪資', '月薪', year(68500, 0)),
        row('獎金', '年終', [42000]),
        row('獎金', '端午', [0, 0, 0, 0, 0, 18000]),
        row('兼職', '接案', [0, 0, 14156, 0, 0, 0, 0, 9838, 0, 0, 14365]),
        row('', '現金股利', [1350, 0, 1690, 0, 0, 2265, 3240, 4800, 2790]),
      ]),
      section('debt', [
        row('信用卡', '現金回饋卡', year(9000, 9000)),
        row('信用卡', '旅遊卡', year(3000, 7000)),
      ]),
      section('expense', [
        row('餐飲', '早餐', year(800, 300)),
        row('餐飲', '午餐', year(2900, 700)),
        row('餐飲', '晚餐', year(4300, 1900)),
        row('交通', '捷運', year(620, 300)),
        row('交通', '計程車', year(100, 700)),
        row('居住', '房租', year(15800, 0)),
        row('居住', '水電瓦斯', year(1799, 2100)),
        row('醫療', '藥品', [0, 469, 171, 244, 0, 0, 331, 195, 266, 0, 636, 194]),
        row('其他', '禮金/紅包', [0, 4352, 2759, 0, 0, 0, 0, 2286, 0, 0, 0, 2429]),
      ]),
    ],
  };
}

const boardCategories = <Json>[
  {'id': 'food', 'name': '餐飲', 'type': 'expense', 'parentId': ''},
  {'id': 'lunch', 'name': '午餐', 'type': 'expense', 'parentId': 'food'},
  {'id': 'fund', 'name': '投資', 'type': 'expense', 'parentId': null},
  {'id': 'pay', 'name': '薪資', 'type': 'income', 'parentId': ''},
];

/// `/api/reports?include=infoBoard` 依序回 [boards]，最後一個一直用。
class BoardServer extends PlanServer {
  BoardServer(this.boards);

  final List<Json> boards;
  int reads = 0;

  @override
  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    if (down || broken.contains(path)) return super.handle(request);
    if (path == '/api/reports' &&
        request.url.queryParameters['include'] == 'infoBoard') {
      requests.add(request);
      final at = reads++;
      return reply({
        'total': 0,
        'infoBoard': boards[at < boards.length ? at : boards.length - 1],
      });
    }
    if (path == '/api/categories') {
      requests.add(request);
      return reply(boardCategories);
    }
    return super.handle(request);
  }
}
