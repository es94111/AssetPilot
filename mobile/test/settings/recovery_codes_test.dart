// 在 App 裡產生復原碼：先確認是本人，只顯示一次，還沒存好就離開要先問。
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/platform/exchange_folder.dart';
import 'package:assetpilot/platform/file_exchange.dart';
import 'package:assetpilot/platform/platform_info.dart';
import 'package:assetpilot/screens/security_screens.dart';
import 'package:assetpilot/screens/settings/confirm_identity.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'steps.dart';

const _step = 'POST /api/account/recovery-codes';

void main() {
  late SettingsServer server;
  late FakeFileExchange files;
  String? copied;
  var asked = 0;
  var allowed = true;

  setUp(() async {
    server = SettingsServer();
    await server.install();
    files = FileExchange.instance = FakeFileExchange();
    copied = null;
    asked = 0;
    allowed = true;
    confirmIdentity = (_) async {
      asked++;
      return allowed;
    };
    addTearDown(() {
      confirmIdentity = askIdentity;
      FileExchange.instance = PhoneFileExchange();
    });
  });

  Future<void> open(WidgetTester tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await openPage(tester, AccountSecurityScreen(onLoggedOut: () {}));
  }

  /// 走到復原碼出現在畫面上。
  Future<void> make(WidgetTester tester) async {
    await press(tester, '換一批新的');
    await press(tester, find.text('換一批新的').last);
  }

  testWidgets('換一批：先確認身分，再說舊的會失效，然後列出十組', (tester) async {
    await open(tester);
    await press(tester, '換一批新的');
    expect(asked, 1);
    expect(server.to(_step), isEmpty, reason: '還沒有同意，不能先換掉');
    expect(has('現在這 9 組會馬上失效'), findsOneWidget);
    await press(tester, find.text('換一批新的').last);
    expect(server.to(_step), hasLength(1));
    for (final code in recoveryCodes) {
      expect(find.byKey(ValueKey(code)), findsOneWidget);
    }
    expect(has('只會顯示這一次'), findsOneWidget);
  });

  testWidgets('沒有通過確認：什麼都不做', (tester) async {
    allowed = false;
    await open(tester);
    await press(tester, '換一批新的');
    expect(find.text('換一批新的復原碼？'), findsNothing);
    expect(server.to(_step), isEmpty);
  });

  testWidgets('第一次產生：不提舊的會失效', (tester) async {
    server.codes = {
      'generated': false,
      'remaining': 0,
      'total': 0,
      'createdAt': null,
    };
    await open(tester);
    await press(tester, '產生復原碼');
    expect(has('會馬上失效'), findsNothing);
    expect(has('會給你 10 組新的'), findsOneWidget);
    await press(tester, find.text('產生復原碼').last);
    expect(find.byKey(ValueKey(recoveryCodes.first)), findsOneWidget);
  });

  testWidgets('複製：內容完整，之後可以直接關掉，狀態也更新了', (tester) async {
    await open(tester);
    await make(tester);
    await press(tester, '複製');
    expect(copied, '${recoveryCodes.join('\n')}\n');
    expect(find.text('已複製'), findsOneWidget);
    await press(tester, '我存好了');
    expect(find.text('把復原碼存好'), findsNothing);
    expect(find.byKey(ValueKey(recoveryCodes.first)), findsNothing);
    expect(find.text('還有 10 組可以用'), findsOneWidget);
  });

  testWidgets('Android：顯示時不能截圖，複製標成敏感內容，關掉才恢復', (tester) async {
    const channel = MethodChannel('assetpilot/private');
    final native = <String>[];
    PlatformInfo.override = AppPlatform.android;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      native.add('${call.method} ${call.arguments}');
      return null;
    });
    addTearDown(() {
      PlatformInfo.override = null;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
    });
    await open(tester);
    expect(native, isEmpty);
    await make(tester);
    expect(native, ['protect true']);
    await press(tester, '複製');
    expect(native.last, 'copy ${recoveryCodes.join('\n')}\n');
    expect(copied, isNull, reason: '不能再用一般的方式複製一次');
    await press(tester, '我存好了');
    expect(native.last, 'protect false');
  });

  testWidgets('長按復原碼不會跳出系統的選單，只能用我們的複製', (tester) async {
    await open(tester);
    await make(tester);
    await tester.longPress(find.byKey(ValueKey(recoveryCodes.first)));
    await settle(tester);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(EditableText),
      ),
      findsNothing,
    );
  });

  testWidgets('離開 App 時先蓋住復原碼，回來再顯示', (tester) async {
    await open(tester);
    await make(tester);
    bool shown() => tester
        .widget<Visibility>(
          find
              .ancestor(
                of: find.byKey(ValueKey(recoveryCodes.first)),
                matching: find.byType(Visibility),
              )
              .first,
        )
        .visible;
    expect(shown(), isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(shown(), isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(shown(), isTrue);
  });

  testWidgets('還沒存好就離開：先問一次，返回鍵也一樣', (tester) async {
    await open(tester);
    await make(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(has('已經抄下來了嗎'), findsOneWidget);
    expect(find.byKey(ValueKey(recoveryCodes.first)), findsOneWidget);
    await press(tester, '複製');
    expect(has('已經抄下來了嗎'), findsNothing);
    await press(tester, '我存好了');
    expect(find.byKey(ValueKey(recoveryCodes.first)), findsNothing);
    await make(tester);
    await press(tester, '我存好了');
    await press(tester, '抄好了，關掉');
    expect(find.byKey(ValueKey(recoveryCodes.first)), findsNothing);
  });

  testWidgets('存成檔案：取消不算存好，暫存檔不留下', (tester) async {
    final temp = await tester.runAsync(
      () => Directory.systemTemp.createTemp('codes'),
    );
    addTearDown(() => temp!.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => temp!.path,
    );
    ExchangeFolder.forget();
    bool working(int asked) =>
        files.asked < asked ||
        temp!.listSync(recursive: true).whereType<File>().isNotEmpty;
    Future<void> save() async {
      final asked = files.asked + 1;
      await tester.tap(find.text('存成檔案'));
      // 真的在寫磁碟，電腦忙的時候會久一點。寫完、收好暫存檔以後再等幾格畫面。
      for (var i = 0, left = 5; i < 400 && left > 0; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 20));
        if (!working(asked)) left--;
      }
    }

    await open(tester);
    await make(tester);
    files.saves = false;
    await save();
    expect(find.text('已存成檔案'), findsNothing);
    files.saves = true;
    await save();
    expect(find.text('已存成檔案'), findsOneWidget);
    expect(files.saved.single.name, 'assetpilot-recovery-codes.txt');
    expect(
      utf8.decode(files.saved.single.bytes),
      '${recoveryCodes.join('\n')}\n',
    );
    expect(temp!.listSync(recursive: true).whereType<File>(), isEmpty);
    await press(tester, '我存好了');
    expect(find.byKey(ValueKey(recoveryCodes.first)), findsNothing);
  });

  testWidgets('沒收到回應：說不確定，不說失敗', (tester) async {
    server.lost.add(_step);
    await open(tester);
    await make(tester);
    expect(has('新的可能已經產生'), findsOneWidget);
    expect(find.text('把復原碼存好'), findsNothing);
    // 再產生一次，以最後看到的為準。
    await press(tester, find.text('換一批新的').last);
    expect(find.byKey(ValueKey(recoveryCodes.first)), findsOneWidget);
  });

  testWidgets('放太久、伺服器又要求確認：在原地確認，不會登出', (tester) async {
    server.staleLogin = true;
    await open(tester);
    await make(tester);
    await press(tester, '重新登入');
    expect(asked, 2);
    expect(has('已確認是你本人'), findsOneWidget);
    server.staleLogin = false;
    await press(tester, find.text('換一批新的').last);
    expect(find.byKey(ValueKey(recoveryCodes.first)), findsOneWidget);
    expect(server.to('POST /api/auth/logout'), isEmpty);
  });

  testWidgets('字級 200%、寬 360：每一組都看得完，按鈕都在', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await make(tester);
    tester.view.physicalSize = const Size(360, 740);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await settle(tester);
    expect(tester.takeException(), isNull);
    final shown = tester.widget<Text>(
      find.byKey(ValueKey(recoveryCodes.first)),
    );
    expect(
      shown.data!.split('-\n').expand((line) => line.split('-')),
      recoveryCodes.first.split('-'),
      reason: '只能在「-」的地方換行，抄寫才不會錯',
    );
    for (final label in ['複製', '存成檔案', '我存好了']) {
      await tester.ensureVisible(find.text(label));
      await tester.pump();
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });
}
