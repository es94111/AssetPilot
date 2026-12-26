// 投資績效測試用的假回應。
import 'invest_rows.dart';

/// 和網頁 `tests/lib/investPlans.test.ts` 同一組數字。
Json webReport([Json more = const {}]) => {
  'currency': 'TWD',
  'summary': {
    'startValue': '1000',
    'endValue': '1500',
    'netFlow': '300',
    'totalGain': '200',
    'contributions': '300',
    'withdrawals': '0',
    'realizedPl': '0',
    'unrealizedChange': '200',
    'dividends': '0',
    'feesAndTaxes': '0',
  },
  'xirr': null,
  'twr': {'status': 'ok', 'twr': '0.1922'},
  'benchmark': {
    'available': true,
    'meta': {'symbol': '0050'},
    'reason': null,
    'return': '0.2242',
    'difference': '-0.0320',
  },
  'trend': [
    {'date': '2025-12-23', 'marketValue': '1000', 'netContributions': '0'},
    {'date': '2026-12-24', 'marketValue': '1500', 'netContributions': '300'},
  ],
  'flows': <Json>[],
  'missingPrices': <Json>[],
  'fx': null,
  ...more,
};

/// 示範帳本近一年的樣子，每月一點。
Json demoReport({String market = 'TW', String base = ''}) {
  final us = market == 'US';
  String date(int i) =>
      DateTime.utc(2025, 12 + i, 24).toIso8601String().substring(0, 10);
  const values = [169835, 330200, 396000, 362100, 571500, 673000, 676000];
  const more = [878000, 968800, 918000, 923000, 834000, 777495];
  const paid = [0, 122000, 151300, 150200, 282000, 308000, 307000];
  const later = [432000, 461500, 376100, 378600, 379000, 377099];
  final rate = us ? 32 : 1;
  String money(num v) => (v / rate).toStringAsFixed(2);
  final summary = {
    'startValue': money(169835),
    'endValue': money(777495),
    'contributions': money(505538),
    'withdrawals': money(128439),
    'netFlow': money(377099),
    'totalGain': money(230561),
    'realizedPl': money(5952),
    'unrealizedChange': money(205684),
    'dividends': money(18925),
    'feesAndTaxes': money(946),
  };
  return {
    'currency': us ? 'USD' : 'TWD',
    'summary': summary,
    'xirr': {'status': 'ok', 'rate': '0.51317099'},
    'twr': {'status': 'ok', 'twr': '0.71552346'},
    'benchmark': {
      'available': true,
      'meta': {'symbol': us ? 'SPY' : '0050'},
      'reason': null,
      'return': '0.39780736',
      'difference': '0.31771610',
    },
    'trend': [
      for (final (i, v) in [...values, ...more].indexed)
        {
          'date': date(i),
          'marketValue': money(v),
          'netContributions': money([...paid, ...later][i]),
        },
    ],
    'flows': [
      for (var i = 0; i < 35; i++)
        {
          'date': date(i ~/ 3),
          'stockId': i.isEven ? 'tsmc' : 'gone',
          'symbol': i.isEven ? '2330' : '9999',
          'kind': i % 7 == 6
              ? 'dividend'
              : i % 5 == 4
              ? 'sell'
              : 'buy',
          'direction': i % 7 == 6 || i % 5 == 4 ? 'out' : 'in',
          'amount': money(12000 + i * 321),
        },
    ],
    'missingPrices': <Json>[],
    'fx': {
      'status': base.isEmpty ? 'identity' : 'ok',
      'baseCurrency': base.isEmpty ? 'TWD' : base,
      'summary': {...summary, 'totalGain': '230561.00'},
    },
    'availableCurrencies': ['TWD', 'JPY', 'USD'],
  };
}
