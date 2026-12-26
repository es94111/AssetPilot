// 一次刪好幾筆買賣：送出前後的檢查，以及伺服器不肯刪時說得出卡在哪幾筆。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/add/plain_error.dart';
import 'package:assetpilot/screens/stocks/invest_models.dart'
    show StockDividend, StockTrade, jsonRows;
import 'package:assetpilot/screens/stocks/invest_text.dart';
import 'package:assetpilot/screens/stocks/trade_removal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'invest_fixture.dart';

const _list = '/api/stock-transactions', _batch = '$_list/batch-delete';

List<StockTrade> _trades(List<Json> rows) =>
    jsonRows(rows, StockTrade.fromJson);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  TradeRemoval removal(
    InvestServer server,
    Set<String> ids, {
    String ledger = 'personal:fixture',
  }) => TradeRemoval(
    _trades(server.trades).where((t) => ids.contains(t.id)).toList(),
    ledgerId: ledger,
    wait: Duration.zero,
  );

  Future<String?> say(TradeRemoval removal) async {
    try {
      await removal.run();
      return null;
    } on AddRefusal catch (refusal) {
      return refusal.message;
    }
  }

  test('只送出選到的，送到選取時的那本帳', () async {
    final server = InvestServer();
    await server.install();
    expect(await say(removal(server, {'t9', 't7'})), isNull);
    expect(server.sent('POST', _batch).single, {
      'ids': ['t9', 't7'],
    });
    expect(
      server.to('POST', _batch).single.headers['x-ledger-id'],
      'personal:fixture',
    );
    expect(server.trades.map((t) => t['id']), isNot(contains('t9')));
    expect(server.trades.length, 7);
  });

  test('有幾筆別處已經刪掉：只送還在的；全都不在就不用送', () async {
    final server = InvestServer();
    await server.install();
    final some = removal(server, {'t9', 't7'});
    server.trades.removeWhere((t) => t['id'] == 't9');
    expect(await say(some), isNull);
    expect(server.sent('POST', _batch).single['ids'], ['t7']);
    final gone = removal(server, {'t5'});
    server.trades.removeWhere((t) => t['id'] == 't5');
    expect(await say(gone), isNull);
    expect(server.to('POST', _batch).length, 1);
  });

  test('別處剛改過，就全部都不刪', () async {
    final server = InvestServer();
    await server.install();
    final work = removal(server, {'t9', 't7'});
    server.trades.firstWhere((t) => t['id'] == 't7')['price'] = 1;
    expect(await say(work), trKey('uiInvestTradesChanged'));
    expect(server.to('POST', _batch), isEmpty);
  });

  test('讀到的不是清單，不能當成都刪掉了', () async {
    final server = InvestServer();
    await server.install();
    final work = removal(server, {'t9'});
    for (final body in [<String, dynamic>{}, 'x', null]) {
      server.on = (_) async => reply(body);
      expect(await say(work), investText('BatchNotSent'));
    }
    server.on = (_) async => http.Response('<html></html>', 200);
    expect(await say(work), investText('BatchNotSent'));
    expect(server.to('POST', _batch), isEmpty);
  });

  // 送出後沒收到可以用的回應。其實有刪掉就是刪好了，沒刪掉要照實說。
  for (final (name, answer) in <(String, http.Response Function())>[
    ('504', () => reply({'error': 'x'}, 504)),
    ('斷線', () => throw http.ClientException('x')),
    ('200 但不是 JSON', () => http.Response('<html></html>', 200)),
    ('200 但格式不對', () => reply({'ok': true})),
  ]) {
    test('$name：查過帳上才說結果', () async {
      final server = InvestServer();
      await server.install();
      final work = removal(server, {'t9', 't7'});
      server.on = (r) async => r.url.path == _batch ? answer() : null;
      expect(await say(work), investText('BatchStill', {'count': '2'}));
      expect(server.to('GET', _list).length, 3); // 送出前一次，之後兩次

      server.on = (r) async {
        if (r.url.path != _batch) return null;
        server.trades.removeWhere((t) => {'t9', 't7'}.contains(t['id']));
        return answer();
      };
      expect(await say(work), isNull);
    });
  }

  test('過一下才刪好：其他頁要再讀一次', () async {
    final server = InvestServer();
    await server.install();
    final work = removal(server, {'t9'});
    var reads = 0;
    late int before;
    server.on = (r) async {
      if (r.url.path == _batch) return reply({}, 504);
      if (++reads == 3) {
        before = ledgerChanges.value;
        server.trades.removeWhere((t) => t['id'] == 't9');
      }
      return null;
    };
    expect(await say(work), isNull);
    expect(ledgerChanges.value, greaterThan(before));
  });

  test('不確定，而且查不到：不說刪好也不說沒刪，再按一次先查', () async {
    final server = InvestServer();
    await server.install();
    final work = removal(server, {'t9'});
    var down = false;
    server.on = (r) async {
      if (r.url.path == _batch) {
        down = true;
        server.trades.removeWhere((t) => t['id'] == 't9');
        return reply({}, 504);
      }
      return down ? reply({}, 500) : null;
    };
    expect(await say(work), investText('BatchUnsure'));
    // 還是連不上時，不能改口說「還沒有刪」。
    ConnectivityService.instance.isOnline.value = false;
    expect(await say(work), investText('BatchUnsure'));
    down = false;
    server.on = null;
    expect(await say(work), isNull);
    expect(server.to('POST', _batch).length, 1);
  });

  test('離線、伺服器忙：還沒有送出', () async {
    final server = InvestServer();
    await server.install();
    final work = removal(server, {'t9'});
    server.on = (_) async => reply({}, 500);
    expect(await say(work), investText('BatchNotSent'));
    ConnectivityService.instance.isOnline.value = false;
    expect(await say(work), investText('BatchOffline'));
    expect(server.to('POST', _batch), isEmpty);
  });

  test('權限變了、舊的伺服器：說原因', () async {
    final server = InvestServer();
    await server.install();
    final work = removal(server, {'t9'});
    server.on = (r) async => r.url.path == _batch ? reply({}, 403) : null;
    expect(await say(work), trKey('uiInvestSaveForbidden'));
    server.on = (r) async =>
        r.url.path == _batch ? http.Response('<html></html>', 404) : null;
    expect(await say(work), trKey('uiAppOldServerAct'));
    expect(server.trades.length, 9);
  });

  test('換了帳本就不送，查到一半才換也一樣', () async {
    final server = InvestServer();
    await server.install();
    final work = removal(server, {'t9'});
    final gate = Completer<http.Response?>();
    server.on = (_) => gate.future;
    final pending = say(work);
    await pumpEventQueue();
    await ApiClient.instance.setActiveLedgerId('family');
    gate.complete();
    expect(await pending, investText('BatchLedger'));
    server.on = null;
    expect(await say(work), investText('BatchLedger'));
    expect(server.to('POST', _batch), isEmpty);
    // 讀的時候問的一直是原本那本。
    expect(
      server.to('GET', _list).map((r) => r.headers['x-ledger-id']).toSet(),
      {'personal:fixture'},
    );
  });

  test('伺服器不肯刪：寫出原因和卡住的股票', () async {
    final server = InvestServer();
    await server.install();
    const reason = '刪除會造成 2026-06-11 持有量為負';
    server.on = (r) async =>
        r.url.path == _batch ? reply({'error': reason}, 400) : null;
    final said = await say(removal(server, {'t1', 't9'}));
    expect(said!.split('\n'), [
      reason,
      '鴻海：選了 1 筆買進，刪掉後 6/11 的股數會不夠賣。',
      '全部都沒有刪，選取都留著。',
    ]);
    expect(server.trades.length, 9);
  });

  group('卡在哪幾筆', () {
    List<String> stuck(
      List<Json> trades,
      Set<String> ids, [
      List<Json> dividends = const [],
    ]) => stuckTrades(
      _trades(trades),
      jsonRows(dividends, StockDividend.fromJson),
      ids,
    );

    test('買進和後面的賣出一起刪，就不會卡住', () {
      final rows = demoTrades();
      expect(stuck(rows, {'t1'}), hasLength(1));
      expect(stuck(rows, {'t1', 't8'}), isEmpty);
      expect(stuck(rows, {'t8'}), isEmpty);
      expect(stuck(rows, {'t9', 't7', 't3'}), isEmpty);
    });

    test('同一天的買賣可以相抵，配股也算進股數', () {
      final rows = [
        trade('b', '2330', 'buy', '2026-05-04', 10, 5),
        trade('s', '2330', 'sell', '2026-05-04', 10, 5),
        trade('x', '2330', 'buy', '2026-05-01', 10, 5),
      ];
      expect(stuck(rows, {'x'}), isEmpty);
      expect(stuck(rows, {'x', 'b'}), hasLength(1));
      expect(
        stuck(
          rows,
          {'x', 'b'},
          [dividend('d', '2330', '2026-05-02', 0, shares: 10)],
        ),
        isEmpty,
      );
    });

    test('原本就不夠的，只有變得更少才算', () {
      final rows = [
        trade('s', '2330', 'sell', '2026-05-01', 10, 5),
        trade('b', '2330', 'buy', '2026-05-04', 10, 5),
        trade('c', '2330', 'buy', '2026-06-04', 10, 5),
      ];
      expect(stuck(rows, {'c'}), isEmpty);
      expect(stuck(rows, {'b'}).single, contains('5/4'));
    });

    test('現股當沖要留著當天同一個帳戶的買進', () {
      final rows = [
        trade('b', '2330', 'buy', '2026-05-04', 10, 5),
        trade('other', '2330', 'buy', '2026-05-04', 10, 5, account: 'bank'),
        trade('s', '2330', 'sell', '2026-05-04', 10, 5)..['day_trade'] = 1,
      ];
      expect(stuck(rows, {'b'}).single, contains('現股當沖'));
      expect(stuck(rows, {'other'}), isEmpty);
      expect(stuck(rows, {'b', 's'}), isEmpty);
    });

    test('很多檔時只列三檔', () {
      final rows = [
        for (var i = 0; i < 5; i++) ...[
          trade('b$i', 'S$i', 'buy', '2026-05-04', 10, 5),
          trade('s$i', 'S$i', 'sell', '2026-05-05', 10, 5),
        ],
      ];
      final lines = stuck(rows, {for (var i = 0; i < 5; i++) 'b$i'});
      expect(lines, hasLength(4));
      expect(lines.last, '還有 2 檔也一樣。');
    });
  });
}
