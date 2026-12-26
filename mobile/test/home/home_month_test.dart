// 首頁換月份：年月一直看得到、回到本月、換月份時整頁要對。
import 'dart:async';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/ledger_changes.dart';
import 'package:assetpilot/screens/dashboard_screen.dart';
import 'package:assetpilot/screens/home/home_controller.dart';
import 'package:assetpilot/screens/home/home_data.dart' show HomeWorthPoint;
import 'package:assetpilot/screens/home/home_upcoming.dart';
import 'package:assetpilot/screens/home/home_worth.dart';
import 'package:assetpilot/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'fixture.dart';

void main() {
  late FakeHomeServer server;
  final before = find.byTooltip(trKey('dashboardFiltersPreviousMonth'));
  final after = find.byTooltip(trKey('dashboardFiltersNextMonth'));
  final back = find.text('回到本月');

  setUp(() async {
    server = FakeHomeServer()..install();
    await ApiClient.instance.setActiveLedgerId('personal:test');
  });

  /// 每個月都有自己的資料，收入寫成月份，看得出是哪一個月的。
  void everyMonth() => server.others['/api/home'] = (request) {
    final month = request.url.queryParameters['yearMonth'];
    if (month == null) return server.home;
    return {
      ...demo('past'),
      'yearMonth': month,
      'income': int.parse(month.replaceAll('-', '')),
    };
  };

  Future<void> open(
    WidgetTester tester, {
    double width = 393,
    double scale = 1,
    bool settle = true,
  }) async {
    tester.view
      ..physicalSize = Size(width, 5000)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: const DashboardScreen(preferenceUserId: 'demo'),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  bool enabled(WidgetTester tester, Finder arrow) =>
      tester
          .widget<IconButton>(
            find.ancestor(of: arrow, matching: find.byType(IconButton)),
          )
          .onPressed !=
      null;

  for (final (width, scale) in [(393.0, 1.0), (360.0, 1.0), (360.0, 2.0)]) {
    testWidgets('年月一直看得到，箭頭不移動，一鍵回到本月 $width $scale', (tester) async {
      everyMonth();
      await open(tester, width: width, scale: scale);
      expect(find.text('2026 年 12 月'), findsWidgets);
      expect(back, findsNothing);
      expect(enabled(tester, after), isFalse, reason: '未來的月份不能看');
      final at = (tester.getCenter(before), tester.getCenter(after));

      for (final label in ['2026 年 11 月', '2026 年 10 月', '2026 年 9 月']) {
        await tap(tester, before);
        expect(find.text(label), findsOneWidget);
        expect(back, findsOneWidget);
        expect((tester.getCenter(before), tester.getCenter(after)), at);
        expect(enabled(tester, after), isTrue);
      }
      for (var i = 0; i < 9; i++) {
        await tap(tester, before);
      }
      expect(find.text('2025 年 12 月'), findsWidgets);
      final screen = tester.getRect(back);
      expect(screen.left, greaterThanOrEqualTo(0));
      expect(screen.right, lessThanOrEqualTo(width));

      await tap(tester, back);
      expect(find.text('2026 年 12 月'), findsWidgets);
      expect(back, findsNothing);
      expect((tester.getCenter(before), tester.getCenter(after)), at);
      expect(enabled(tester, after), isFalse);
      expect(server.to('/api/home').last.url.query, isEmpty);
    });
  }

  testWidgets('換月份會唸出是哪一個月', (tester) async {
    final handle = tester.ensureSemantics();
    everyMonth();
    await open(tester);
    await tap(tester, before);
    expect(
      tester.getSemantics(find.text('2026 年 11 月')),
      isSemantics(label: '2026 年 11 月', isLiveRegion: true),
    );
    expect(
      tester.getSemantics(back),
      isSemantics(label: '回到本月', isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });

  testWidgets('iPhone 自己唸出換到的月份', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final said = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      (message) async {
        final event = message! as Map;
        if (event['type'] == 'announce') {
          said.add((event['data'] as Map)['message']);
        }
        return null;
      },
    );
    everyMonth();
    await open(tester);
    await tap(tester, before);
    await tap(tester, back);
    expect(said, ['2026 年 11 月', '2026 年 12 月']);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('過去的月份也有全部區塊；總資產、接下來 7 天用最新的', (tester) async {
    await open(tester);
    await tap(tester, before);
    for (final title in ['最近交易', '花在哪裡', '總資產', '接下來 7 天', '每日消費']) {
      expect(find.text(title), findsWidgets, reason: title);
    }
    expect(find.byType(HomeWorthCard), findsOneWidget);
    expect(find.byType(HomeUpcomingCard), findsOneWidget);
    expect(server.to('/api/net-worth'), hasLength(1), reason: '走勢不用再讀');
  });

  testWidgets('新月份還在讀：和月份無關的留著，讀到的是最後一個月', (tester) async {
    everyMonth();
    await open(tester);
    final waiting = <String, Completer<void>>{};
    ApiClient.testClientFactory = () => MockClient((request) async {
      final month = request.url.queryParameters['yearMonth'];
      if (month != null) await (waiting[month] = Completer()).future;
      return server.handle(request);
    });
    for (var i = 0; i < 3; i++) {
      await tester.tap(before);
      await tester.pump();
    }
    expect(find.text('2026 年 9 月'), findsOneWidget);
    expect(find.text('9 月結餘'), findsOneWidget);
    expect(find.byType(HomeWorthCard), findsOneWidget);
    expect(find.text('6 張發票待確認'), findsOneWidget);
    // 先按的月份最後才回來，也不能蓋掉。
    for (final month in ['2026-09', '2026-11', '2026-10']) {
      waiting[month]!.complete();
      await tester.pumpAndSettle();
      expect(find.text('2026 年 9 月'), findsOneWidget);
      expect(find.text('11/30'), findsWidgets);
    }
    await tester.tap(find.text('收入'));
    await tester.pumpAndSettle();
    expect(find.text('合計 202,609'), findsOneWidget);
  });

  testWidgets('過去的月份往下拉：本月的待處理、總資產與走勢也更新', (tester) async {
    await open(tester);
    await tap(tester, before);
    (server.home['todo'] as Map)['invoices'] = 2;
    for (final json in [server.home, server.past]) {
      (json['netWorth'] as Map)['total'] = 3000000;
    }
    final reads = server.to('/api/home').length;
    unawaited(
      tester.state<RefreshIndicatorState>(find.byType(RefreshIndicator)).show(),
    );
    await tester.pumpAndSettle();
    final queries = [
      for (final r in server.to('/api/home').skip(reads)) r.url.query,
    ];
    expect(queries.toSet(), {'', 'yearMonth=2026-11'});
    expect(server.to('/api/net-worth'), hasLength(2));
    expect(find.byTooltip('待處理，2 件'), findsWidgets);
    expect(find.text('3,000,000'), findsOneWidget);
    expect(find.text('2026 年 11 月'), findsOneWidget, reason: '留在原本的月份');
  });

  group('資料', () {
    Future<HomeController> controller() async {
      final home = HomeController(userId: 'demo');
      addTearDown(home.dispose);
      await home.start();
      await pumpEventQueue();
      return home;
    }

    test('改了帳馬上換月份，總資產走勢還是會重讀', () async {
      final home = await controller();
      expect(server.to('/api/net-worth'), hasLength(1));
      unawaited(home.refresh());
      home.shiftMonth(-1);
      await pumpEventQueue();
      expect(home.data!.month, DateTime(2026, 11));
      expect(server.to('/api/net-worth'), hasLength(2));
      home.showMonth(null);
      await pumpEventQueue();
      expect(server.to('/api/net-worth'), hasLength(2));
    });

    test('比較早送出的舊回應，不能蓋掉最新的總資產', () async {
      final home = await controller();
      final slow = Completer<void>();
      ApiClient.testClientFactory = () => MockClient((request) async {
        if (request.url.queryParameters['yearMonth'] != null) {
          final old = await server.handle(request);
          await slow.future;
          return old;
        }
        return server.handle(request);
      });
      home.shiftMonth(-1);
      await pumpEventQueue();
      (server.home['netWorth'] as Map)['total'] = 1;
      home.showMonth(null);
      await pumpEventQueue();
      slow.complete();
      await pumpEventQueue();
      expect(home.latest!.worth.total, 1);
      expect(home.isCurrent, isTrue);
    });

    test('讀不到的月份回到本月，馬上有剛才的內容', () async {
      final home = await controller();
      server.others['/api/home'] = (_) => throw http.ClientException('x');
      home.shiftMonth(-1);
      expect(home.data, isNull);
      expect(home.latest, isNotNull);
      home.showMonth(null);
      expect(home.data!.month, DateTime(2026, 12));
      expect(home.failed, isFalse);
    });

    test('帳目變了只多讀一次本月，不會自己一直讀', () async {
      final home = await controller();
      home.shiftMonth(-1);
      await pumpEventQueue();
      final reads = server.to('/api/home').length;
      ledgerChanges.value++;
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await pumpEventQueue();
      expect(server.to('/api/home'), hasLength(reads + 2));
    });

    test('走勢從開始記帳那個月畫起', () {
      HomeWorthPoint point(num total) =>
          HomeWorthPoint.fromJson({'date': '2026-11-30', 'total': total});
      expect(homeWorthTrend([point(0), point(0)]), isEmpty);
      expect(
        [
          for (final p in homeWorthTrend([
            point(0),
            point(5),
            point(0),
            point(7),
          ]))
            p.total,
        ],
        [5, 0, 7],
        reason: '中間真的是 0 的月份照畫',
      );
    });
  });
}
