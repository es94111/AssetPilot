// 記一筆的各種狀態，在各種尺寸畫一次。平常只檢查不溢出，AP_SHOTS 有值時存圖。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/platform/notification_capture.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';
import 'add_harness.dart';

const _phone360 = Device('w360', TargetPlatform.android, Size(360, 640), 24, 0);
const _android = Device('and', TargetPlatform.android, Size(412, 915), 40, 24);
const _wide = Device('land', TargetPlatform.iOS, Size(852, 393), 0, 21);

const _all = [Device.iphone, _android, _phone360, Device.tablet, _wide];

void main() {
  setUpAdd();

  Future<void> draw(
    WidgetTester tester,
    String name, {
    List<Device> devices = const [Device.iphone, _phone360],
    List<Brightness> themes = const [Brightness.light],
    List<double> scales = const [1],
    TransactionFormScreen screen = const TransactionFormScreen(),
    FakeServer Function()? server,
    Future<void> Function()? act,
  }) async {
    for (final device in devices) {
      for (final theme in themes) {
        for (final scale in scales) {
          final fake = (server ?? FakeServer.new)();
          ApiClient.testClientFactory = fake.client;
          await shoot(
            tester,
            name,
            device,
            KeyedSubtree(key: UniqueKey(), child: screen),
            brightness: theme,
            textScale: scale,
            act: () async {
              await tester.pump(const Duration(milliseconds: 100));
              await act?.call();
              await tester.pump(const Duration(milliseconds: 50));
              await tester.pump(const Duration(seconds: 2));
            },
          );
        }
      }
    }
  }

  testWidgets('支出', (tester) async {
    await draw(
      tester,
      'expense',
      devices: _all,
      themes: Brightness.values,
      act: () async {
        await press(tester, '85+35');
        await choose(tester, '咖啡');
      },
    );
  });

  testWidgets('店名的分類建議', (tester) async {
    FakeServer server() => FakeServer(
      on: (_, path, _) => path == '/api/transactions/suggestions'
          ? reply({
              'enabled': true,
              'suggestions': [
                for (final id in ['衣服', '點心', '日用品']) {'categoryId': id},
              ],
            })
          : null,
    );
    Future<void> fill({required bool open}) async {
      Future<void> settle() async {
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
      }

      await press(tester, '1280');
      await tester.tap(find.byKey(const ValueKey('add-note')));
      await settle();
      await tester.enterText(find.byType(TextField).last, '路易');
      await settle();
      if (open) return;
      await tester.tap(find.text('完成').last);
      await settle();
    }

    await draw(
      tester,
      'suggested',
      devices: _all,
      themes: Brightness.values,
      server: server,
      act: () => fill(open: false),
    );
    await draw(
      tester,
      'suggested',
      devices: [Device.iphone, _phone360, _wide],
      scales: [2],
      server: server,
      act: () => fill(open: false),
    );
    await draw(
      tester,
      'suggested-typing',
      devices: [Device.iphone, _phone360, _wide],
      server: server,
      act: () => fill(open: true),
    );
  });

  testWidgets('剛打開', (tester) async {
    await draw(tester, 'blank');
  });

  testWidgets('字級 200%', (tester) async {
    await draw(
      tester,
      'expense',
      devices: [Device.iphone, _phone360, _android],
      scales: [1.3, 2],
      act: () async {
        await press(tester, '85+35');
        await choose(tester, '早餐');
      },
    );
  });

  testWidgets('收入', (tester) async {
    await draw(
      tester,
      'income',
      act: () async {
        await tester.tap(find.text('收入'));
        await tester.pump();
        await press(tester, '68500');
        await choose(tester, '薪資');
      },
    );
  });

  testWidgets('轉帳', (tester) async {
    await draw(
      tester,
      'transfer',
      themes: Brightness.values,
      scales: [1, 2],
      act: () async {
        await tester.tap(find.text('轉帳'));
        await tester.pump();
        await press(tester, '500');
      },
    );
  });

  testWidgets('外幣刷卡', (tester) async {
    await draw(
      tester,
      'foreign',
      screen: const TransactionFormScreen(initialAccount: '現金回饋卡'),
      act: () async {
        await tester.tap(find.byKey(const ValueKey('add-currency')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byKey(const ValueKey('pick-currency-USD')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        await press(tester, '12.5');
      },
    );
  });

  testWidgets('很長的算式', (tester) async {
    await draw(
      tester,
      'long',
      act: () => press(tester, '1200+350+89*3+1250-45+960/4+120'),
    );
  });

  testWidgets('九位數', (tester) async {
    await draw(tester, 'digits', act: () => press(tester, '987654321'));
  });

  testWidgets('沒有分類就按存好', (tester) async {
    await draw(
      tester,
      'need-category',
      themes: Brightness.values,
      act: () async {
        await press(tester, '120');
        await tester.tap(saveButton);
      },
    );
  });

  testWidgets('沒有存成', (tester) async {
    await draw(
      tester,
      'failed',
      themes: Brightness.values,
      server: () => FakeServer(
        on: (method, path, _) => method == 'POST' && path == '/api/transactions'
            ? reply({'error': '分類不存在或無權限'}, 400)
            : null,
      ),
      act: () async {
        await press(tester, '120');
        await choose(tester, '咖啡');
        await tester.pump();
        await tester.tap(saveButton);
        await tester.pump(const Duration(milliseconds: 100));
      },
    );
  });

  testWidgets('連續記帳', (tester) async {
    await draw(
      tester,
      'continuous',
      act: () async {
        await tester.tap(find.byKey(const ValueKey('add-continuous')));
        for (final amount in ['120', '420']) {
          await press(tester, amount);
          await choose(tester, '咖啡');
          await tester.pump();
          await tester.tap(saveButton);
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(milliseconds: 100));
        }
      },
    );
  });

  testWidgets('填過的欄位', (tester) async {
    await draw(
      tester,
      'filled',
      screen: TransactionFormScreen(
        existing: fixtureTxn({
          'excludeFromStats': true,
          'tags': [
            {'id': 't1', 'name': '出差', 'isActive': true},
          ],
        }),
      ),
      devices: [Device.iphone, _phone360, Device.tablet],
      themes: Brightness.values,
    );
  });

  testWidgets('通知草稿', (tester) async {
    final draft = NotificationDraft.fromMap('u', {
      'id': 'a' * 32,
      'sourceName': 'LINE Pay',
      'merchant': '路易莎咖啡',
      'status': 'ready',
      'amount': '120',
      'currency': 'TWD',
      'possibleDuplicate': true,
    });
    await draw(
      tester,
      'notification',
      screen: TransactionFormScreen(notificationDraft: draft),
    );
  });

  testWidgets('幣別跟著帳戶換了', (tester) async {
    await draw(
      tester,
      'currency-followed',
      act: () async {
        await press(tester, '1200');
        await tester.tap(find.byKey(const ValueKey('add-account')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('日幣帳戶'));
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
  });

  testWidgets('別的地方改過', (tester) async {
    await draw(
      tester,
      'conflict',
      devices: [Device.iphone, _phone360],
      scales: [1, 2],
      screen: TransactionFormScreen(existing: fixtureTxn({'updatedAt': 1000})),
      server: () => FakeServer(
        on: (method, path, _) => switch ((method, path)) {
          ('PUT', _) => reply({'error': '已被修改'}, 409),
          ('GET', '/api/transactions/old') => reply({
            'id': 'old',
            'type': 'expense',
            'amount': 420,
            'date': '2026-12-20',
            'categoryId': '午餐',
            'accountId': '現金回饋卡',
            'note': '和風拉麵加蛋',
            'updatedAt': 2000,
          }),
          _ => null,
        },
      ),
      act: () async {
        await press(tester, '500');
        await tester.tap(saveButton);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
  });

  testWidgets('讀不到資料', (tester) async {
    await draw(
      tester,
      'offline',
      server: () => FakeServer(on: (_, _, _) => reply({'error': '忙碌'}, 500)),
      act: () => press(tester, '120'),
    );
  });

  testWidgets('全部分類與標籤', (tester) async {
    Future<void> settle() async {
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }

    await draw(
      tester,
      'categories',
      act: () async {
        await tester.tap(find.bySemanticsLabel('全部分類'));
        await settle();
      },
    );
    await draw(
      tester,
      'tags',
      devices: [Device.iphone],
      act: () async {
        await tester.tap(find.byKey(const ValueKey('add-tags')));
        await settle();
        await tester.tap(find.byKey(const ValueKey('pick-tag-t1')));
      },
    );
  });
}
