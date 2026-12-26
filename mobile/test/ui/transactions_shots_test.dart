// 交易清單與明細的各種畫面。平常只檢查不溢出，設了 AP_SHOTS 才存圖。

import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/screens/offline_drafts_screen.dart';
import 'package:assetpilot/screens/transactions_screen.dart';
import 'package:assetpilot/screens/transactions/tx_detail_body.dart';
import 'package:assetpilot/screens/transactions/tx_filter.dart';
import 'package:assetpilot/screens/transactions/tx_header.dart';
import 'package:assetpilot/screens/transactions/tx_photos.dart';
import 'package:assetpilot/screens/transactions/tx_row.dart';
import 'package:assetpilot/ui/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'shots.dart';
import 'tx_fixture.dart';

const _light = Brightness.light;
const _dark = Brightness.dark;

/// 規格要看的七種畫面：兩種手機、窄螢幕、平板、字級兩倍、深色。
const _every = [
  (Device.iphone, _light, 1.0),
  (Device.iphone, _dark, 1.0),
  (Device.android, _light, 1.0),
  (Device.narrow, _light, 1.0),
  (Device.narrow, _light, 2.0),
  (Device.tablet, _light, 1.0),
  (Device.tablet, _dark, 1.0),
];

const _phones = [
  (Device.iphone, _light, 1.0),
  (Device.android, _dark, 1.0),
  (Device.narrow, _light, 2.0),
];

class _App extends StatelessWidget {
  _App(this.page);

  final Widget page;
  final _navigators = {
    for (final id in apSectionIds) id: GlobalKey<NavigatorState>(),
  };

  @override
  Widget build(BuildContext context) => ApShell(
    selected: 'transactions',
    pinned: const ['transactions', 'stocks'],
    navigators: _navigators,
    pageBuilder: (id) => id == 'transactions' ? page : const SizedBox(),
    onSelected: (_) {},
    onAdd: (_) {},
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _shots(
  WidgetTester tester,
  String name,
  List<(Device, Brightness, double)> looks, {
  Widget? page,
  Future<void> Function()? act,
}) async {
  fakePhotos();
  for (final (device, brightness, scale) in looks) {
    await shoot(
      tester,
      name,
      device,
      _App(page ?? const TransactionsScreen()),
      brightness: brightness,
      textScale: scale,
      act: () async {
        await act?.call();
        await _settle(tester);
      },
    );
  }
  realPhotos();
}

/// iPhone 的確認視窗用系統字型，測試環境沒有，改用內建字型才看得到字。
Future<void> _loadSystemFont() async {
  for (final family in ['CupertinoSystemText', 'CupertinoSystemDisplay']) {
    final loader = FontLoader(family)
      ..addFont(rootBundle.load('assets/fonts/NotoSansTC.ttf'));
    await loader.load();
  }
}

void main() {
  setUpAll(_loadSystemFont);

  Finder row(String id) => find.byWidgetPredicate(
    (widget) => widget is TxRow && widget.tx.id == id,
    skipOffstage: false,
  );

  /// 清單捲到才建立列，慢慢捲到看得見為止。
  Future<void> reveal(WidgetTester tester, String id) async {
    await tester.dragUntilVisible(
      row(id),
      find.byType(CustomScrollView),
      const Offset(0, -150),
    );
    await tester.ensureVisible(row(id));
    await tester.pump();
  }

  Future<void> open(WidgetTester tester, String id) async {
    await reveal(tester, id);
    await tester.tap(row(id));
    await _settle(tester);
  }

  testWidgets('清單', (tester) async {
    await TxServer().install();
    await _shots(tester, 'list', _every);
    await _shots(
      tester,
      'scrolled',
      _phones,
      act: () =>
          tester.drag(find.byType(CustomScrollView), const Offset(0, -420)),
    );
  });

  testWidgets('很長的名稱、九位數、外幣與轉帳', (tester) async {
    await TxServer(rows: TxServer.extreme()).install();
    await _shots(tester, 'extreme', _every);
  });

  testWidgets('沒有資料、找不到、讀取失敗、讀取中', (tester) async {
    final server = TxServer(rows: []);
    await server.install();
    await _shots(tester, 'empty', _phones);
    server.rows = TxServer.sample();
    await _shots(
      tester,
      'nomatch',
      _phones,
      act: () async {
        await tester.tap(find.byTooltip('搜尋'));
        await tester.pump();
        await tester.enterText(find.byType(TextField), '相機');
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
    server.override = (request) => request.url.path == '/api/transactions'
        ? reply({'error': 'x'}, 500)
        : null;
    await _shots(tester, 'error', _phones);
  });

  testWidgets('唯讀帳本', (tester) async {
    await TxServer().install(readOnly: true);
    await _shots(tester, 'readonly', _phones);
    await _shots(
      tester,
      'readonly-detail',
      _phones,
      act: () => open(tester, 'market'),
    );
  });

  testWidgets('多選、左滑與刪除確認', (tester) async {
    await TxServer().install();
    await _shots(
      tester,
      'select',
      _every,
      act: () async {
        await reveal(tester, 'dumpling');
        await tester.longPress(row('dumpling'));
        await tester.pump();
        for (final id in ['egg', 'out', 'market']) {
          await reveal(tester, id);
          await tester.tap(row(id));
          await tester.pump();
        }
      },
    );
    await _shots(
      tester,
      'swipe',
      _phones,
      act: () async {
        await reveal(tester, 'dumpling');
        await tester.drag(row('dumpling'), const Offset(-200, 0));
      },
    );
    await _shots(
      tester,
      'delete',
      _phones,
      act: () async {
        await reveal(tester, 'hotel');
        await tester.drag(row('hotel'), const Offset(-200, 0));
        await _settle(tester);
        await tester.tap(find.text('刪除'));
      },
    );
  });

  testWidgets('篩選面板', (tester) async {
    await TxServer().install();
    for (final (name, chip) in [
      ('month', '本月 12/1–12/31'),
      ('account', '帳戶'),
      ('category', '分類'),
      ('more', '更多'),
    ]) {
      await _shots(
        tester,
        'filter-$name',
        [..._phones, (Device.tablet, _light, 1.0)],
        act: () async {
          // 平板側欄也有「帳戶」和「更多」，要按的是篩選標籤。
          final target = find.descendant(
            of: find.byType(TxFilterBar),
            matching: find.text(chip),
          );
          await tester.ensureVisible(target);
          await tester.pump();
          await tester.tap(target);
        },
      );
    }
    await _shots(
      tester,
      'filtered',
      _phones,
      page: TransactionsScreen(
        initialCashFlow: (
          month: DateTime(2026, 12),
          type: CashFlowType.expense,
        ),
        initialCategoryId: 'food',
        categorySourceReport: true,
      ),
    );
  });

  testWidgets('排序、標籤條件與匯出進度', (tester) async {
    final server = TxServer();
    await server.install();
    Finder inBar(String text) => find.descendant(
      of: find.byType(TxFilterBar),
      matching: find.text(text),
    );
    await _shots(
      tester,
      'sorted',
      _every,
      page: const TransactionsScreen(
        initialFilter: TxFilter(sort: 'amount_desc'),
      ),
    );
    const tags = TransactionsScreen(
      initialFilter: TxFilter(
        tagIds: ['t-home', 't-trip'],
        everyTag: true,
        sort: 'date_asc',
      ),
    );
    await _shots(
      tester,
      'tags',
      _phones,
      page: tags,
      act: () async {
        await tester.ensureVisible(inBar('家用 和 日本旅行'));
        await tester.pump();
      },
    );
    await _shots(
      tester,
      'filter-more-tags',
      [..._phones, (Device.tablet, _light, 1.0)],
      page: tags,
      act: () async {
        await tester.ensureVisible(inBar('家用 和 日本旅行'));
        await tester.pump();
        await tester.tap(inBar('家用 和 日本旅行'));
        await _settle(tester);
        await tester.ensureVisible(find.text('每個都有'));
      },
    );
    server.override = (request) {
      final query = request.url.queryParameters;
      if (query['limit'] != '500') return null;
      // 第二頁停在這裡，畫面留在讀取中。
      if (query['page'] == '2') return reply({'error': 'x'}, 503);
      return reply({
        'data': [
          for (var i = 0; i < 500; i++)
            tx('row$i', '2026-12-24', i, 'lunch', 'card', '$i'),
        ],
        'total': 1203,
        'page': 1,
        'totalPages': 3,
      });
    };
    await _shots(
      tester,
      'exporting',
      _phones,
      act: () => tester.tap(find.text('匯出')),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('篩選一個帳戶', (tester) async {
    await TxServer().install();
    await _shots(
      tester,
      'account-in',
      _every,
      act: () async {
        final chip = find.descendant(
          of: find.byType(TxFilterBar),
          matching: find.text('帳戶'),
        );
        await tester.ensureVisible(chip);
        await tester.pump();
        await tester.tap(chip);
        await _settle(tester);
        await tester.tap(find.text('現金回饋卡').last);
      },
    );
  });

  testWidgets('明細', (tester) async {
    await TxServer().install();
    for (final (name, id) in [
      ('market', 'market'),
      ('fx', 'hotel'),
      ('transfer', 'out'),
      ('rent', 'rent'),
    ]) {
      await _shots(
        tester,
        'detail-$name',
        name == 'market' ? _every : _phones,
        act: () => open(tester, id),
      );
    }
    await _shots(
      tester,
      'detail-market-end',
      _phones,
      act: () async {
        await open(tester, 'market');
        await tester.drag(find.byType(ListView).last, const Offset(0, -900));
        await tester.pump();
        await loadPhotos(tester);
      },
    );
  });

  testWidgets('照片', (tester) async {
    await TxServer().install();
    await _shots(
      tester,
      'photo',
      _phones,
      act: () async {
        await open(tester, 'market');
        await tester.scrollUntilVisible(
          find.byType(TxPhotos),
          300,
          scrollable: find
              .descendant(
                of: find.byType(TxDetailBody),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pump();
        final photo = find.descendant(
          of: find.byType(TxPhotos),
          matching: find.byType(Image),
        );
        await tester.tap(photo.first);
        await _settle(tester);
        await loadPhotos(tester);
      },
    );
  });

  testWidgets('名稱很長、金額很大的明細', (tester) async {
    await TxServer(rows: TxServer.extreme()).install();
    await _shots(
      tester,
      'detail-extreme',
      _phones,
      act: () => open(tester, 'usd'),
    );
  });

  testWidgets('離線草稿', (tester) async {
    await TxServer().install();
    OfflineDraftStore.overrideBackend = <String, String>{};
    final service = OfflineDraftService.instance;
    await service.bind(userId: 'u', ledgerId: 'personal:fixture');
    addTearDown(() {
      service.pause();
      OfflineDraftStore.overrideBackend = null;
    });
    await service.save(
      payload: {
        'type': 'expense',
        'amount': 120,
        'currency': 'TWD',
        'date': '2026-12-24',
        'note': '山上的咖啡店',
      },
    );
    await service.save(
      payload: {
        'type': 'expense',
        'amount': 1280,
        'currency': 'JPY',
        'date': '2026-12-23',
        'note': '',
      },
      postedTransactionId: 'posted',
    );
    await _shots(tester, 'drafts-notice', _phones);
    await _shots(tester, 'drafts', _phones, page: const OfflineDraftsScreen());
    await _shots(
      tester,
      'drafts-discard',
      [(Device.iphone, _light, 1.0)],
      page: const OfflineDraftsScreen(),
      act: () => tester.tap(find.text('捨棄').last),
    );
  });
}
