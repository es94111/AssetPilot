// 對帳頁的各種情況。平常只檢查不溢出、不出錯；要存成圖：
//   AP_SHOTS=/tmp/shots flutter test test/reconciliation/reconcile_shots_test.dart
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/reconciliation/reconciliation_screen.dart';
import 'package:assetpilot/screens/reconciliation/result_screen.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../plan/plan_shell.dart';
import '../ui/shots.dart';
import 'fixture.dart';

typedef _Act = Future<void> Function(WidgetTester tester);

const _light = Brightness.light, _dark = Brightness.dark;

const _looks = [
  (Device.iphone, _light, 1.0),
  (Device.android, _dark, 1.0),
  (longIos, _light, 1.0),
  (Device.tablet, _light, 1.0),
  (padWide, _dark, 1.0),
  (phoneWide, _light, 1.0),
  (longNarrow, _light, 2.0),
];

void main() {
  setUpAll(loadSystemFont);

  void shot(
    String name, {
    List<(Device, Brightness, double)> looks = _looks,
    void Function(ReconcileServer server)? setUp,
    _Act? before,
    Widget Function(ReconcileServer server)? page,
    _Act? act,
  }) {
    for (final (device, brightness, scale) in looks) {
      testWidgets('$name ${device.name} ${brightness.name} $scale', (
        tester,
      ) async {
        final server = ReconcileServer()..start();
        setUp?.call(server);
        await before?.call(tester);
        await shoot(
          tester,
          name,
          device,
          page?.call(server) ?? const ReconciliationScreen(accountId: 'bank'),
          brightness: brightness,
          textScale: scale,
          act: () async {
            await tester.pump(const Duration(seconds: 3));
            await tester.pump(const Duration(milliseconds: 400));
            await act?.call(tester);
          },
        );
      });
    }
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    final list = find.byType(Scrollable).first;
    for (var i = 0; i < 30 && what.evaluate().isEmpty; i++) {
      await tester.drag(list, const Offset(0, -200));
      await tester.pump();
    }
    await tester.ensureVisible(what.last);
    await tester.pump();
    await tester.tap(what.last);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  const one = [
    (Device.iphone, _light, 1.0),
    (longNarrow, _light, 2.0),
    (Device.tablet, _dark, 1.0),
  ];

  shot('empty');
  shot(
    'history',
    setUp: (s) => s
      ..addSession()
      ..addSession(diffs: []),
  );
  shot(
    'viewer',
    looks: one,
    setUp: (s) => s
      ..ledgers = [
        {'id': 'family', 'name': '一家人', 'role': 'viewer'},
      ]
      ..addSession(),
    before: (tester) => tester.runAsync(
      () => ApiClient.instance.setActiveLedgerId('family', readOnly: true),
    ),
  );
  shot('failed', looks: one, setUp: (s) => s.down = true);

  _Act pick(String text, {String name = '玉山銀行_202612.csv'}) => (tester) async {
    pickNext(name, text);
    await tap(tester, find.text('選擇檔案'));
  };
  shot('picked', act: pick(statementCsv));
  shot(
    'bad-rows',
    looks: one,
    act: pick('$statementCsv合計,,"3,320","52,000",\n備註：以上僅供參考\n'),
  );
  shot('unknown', act: pick('2026/12/01,早餐,-65\n2026/12/02,午餐,-120\n'));
  shot(
    'need-account',
    looks: one,
    act: (tester) async {
      await tap(tester, find.text('開始比對'));
    },
  );

  Widget result(ReconcileServer server) =>
      ReconcileResultScreen(id: server.addSession(skipped: {'BUYSTOCK': 2}));
  shot('result', page: result);
  shot(
    'result-same',
    looks: one,
    page: (s) => ReconcileResultScreen(id: s.addSession(diffs: [])),
  );
  shot(
    'result-hidden',
    looks: one,
    page: result,
    before: (tester) => tester.runAsync(() => setAmountsHidden(true)),
  );
  shot(
    'result-marked',
    looks: one,
    page: result,
    act: (tester) async {
      for (var i = 0; i < 4; i++) {
        await tap(tester, find.text('標示沒問題').first);
      }
    },
  );
  shot(
    'add',
    page: result,
    act: (tester) async {
      await tap(tester, find.text('補記這一筆'));
    },
  );

  /// 只有一筆，補記面板打開著。
  void adding(
    String name,
    num bank, {
    String account = 'bank',
    String currency = 'TWD',
    bool save = false,
  }) => shot(
    name,
    looks: one,
    page: (s) => ReconcileResultScreen(
      id: s.addSession(
        accountId: account,
        currency: currency,
        diffs: [
          diff(
            7001,
            'statement_only',
            '2026-12-20',
            income: true,
            bank: bank,
            bankText: '利息',
          ),
        ],
      ),
    ),
    act: (tester) async {
      await tap(tester, find.text('補記這一筆'));
      if (save) await tap(tester, find.text('存好'));
    },
  );
  adding('add-rounded', 100.5);
  adding('added-rounded', 100.5, save: true);
  adding('add-foreign', 12.5, account: 'usd', currency: 'USD');
  adding('add-unknown', 12.5, account: 'usd', save: true);
  adding('add-tiny', .3);
  shot(
    'too-many',
    looks: one,
    act: pick('日期,金額\n${List.filled(20001, '20261201,1').join('\n')}'),
  );
}
