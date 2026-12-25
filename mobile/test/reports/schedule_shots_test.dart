// 定期寄送在各種裝置與情況下的樣子。平常只檢查不溢出，AP_SHOTS 有給時存圖。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/report_schedule_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'report_shell.dart';
import 'schedule_fixture.dart';

void main() {
  late ScheduleServer server;
  setUp(() async {
    server = ScheduleServer()..start();
    await ApiClient.instance.setActiveLedgerId(personalLedger);
  });

  Future<void> page(
    WidgetTester tester,
    String name,
    Device device, {
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Future<void> Function()? act,
  }) => shoot(
    tester,
    'sch-$name',
    device,
    const PageShell(ReportScheduleScreen()),
    brightness: brightness,
    textScale: textScale,
    act: act,
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('清單', (tester) async {
    for (final device in [
      Device.iphone,
      Device.narrow,
      big430,
      Device.tablet,
      padWide,
      phoneWide,
    ]) {
      await page(tester, 'list', device);
    }
    await page(tester, 'list', Device.iphone, brightness: Brightness.dark);
    await page(tester, 'list', longNarrow, textScale: 2);
    server.admin = true;
    await page(tester, 'admin', longIos);
    await page(
      tester,
      'test',
      Device.android,
      act: () => tap(tester, find.text('寄一封測試信').first),
    );
    server.lost.add('POST /api/admin/report-schedules/rs_1/run-now');
    await page(
      tester,
      'test-unsure',
      Device.android,
      act: () async {
        await tap(tester, find.text('寄一封測試信').first);
        await tap(tester, find.text('寄出'));
      },
    );
  });

  testWidgets('還沒有、離線、讀不到', (tester) async {
    server.schedules = [];
    await page(tester, 'empty', Device.iphone);
    await page(tester, 'empty', padWide);
    server.broken.add('/api/user/report-schedules');
    await page(tester, 'broken', Device.iphone);
    server.broken.clear();
    server.down = true;
    await page(
      tester,
      'offline',
      Device.android,
      act: () => tester.pump(const Duration(seconds: 6)),
    );
  });

  testWidgets('表單', (tester) async {
    Future<void> edit(int index) => tap(tester, find.text('修改').at(index));
    for (final device in [Device.iphone, Device.narrow, Device.tablet]) {
      await page(tester, 'form', device, act: () => edit(0));
    }
    await page(
      tester,
      'form',
      Device.android,
      brightness: Brightness.dark,
      act: () => edit(1),
    );
    await page(tester, 'form', longNarrow, textScale: 2, act: () => edit(0));
    for (final device in [Device.iphone, Device.android]) {
      await page(
        tester,
        'time',
        device,
        act: () async {
          await edit(0);
          await tap(tester, find.text('09:00').last);
        },
      );
    }
    await page(
      tester,
      'delete',
      Device.android,
      act: () async {
        await edit(0);
        await tap(tester, find.byTooltip('刪除'));
      },
    );
    await page(
      tester,
      'conflict',
      Device.android,
      act: () async {
        await edit(0);
        server.schedules[0] = {...server.schedules[0], 'hour': 10};
        await tap(tester, find.text('存好修改'));
      },
    );
    server.schedules = [schedule('rs_9', ledgerId: 'club')];
    await page(tester, 'lost', Device.iphone, act: () => edit(0));
  });
}
