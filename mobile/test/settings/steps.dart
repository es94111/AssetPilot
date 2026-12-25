// 設定類頁面的測試步驟。
import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/theme.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

export '../entry/more_fixture.dart' show catchLinks;
export 'settings_fixture.dart';

/// 打開一頁，畫面夠長，不用一直捲。
Future<void> openPage(
  WidgetTester tester,
  Widget page, {
  Size size = const Size(400, 6000),
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    // 每次都是全新的 App，上一次打開的頁面不會留著。
    MaterialApp(
      key: UniqueKey(),
      theme: buildAssetPilotTheme(Brightness.light),
      locale: appLocale,
      supportedLocales: [appLocale],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      home: page,
    ),
  );
  await settle(tester);
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> press(WidgetTester tester, Object what) async {
  final target = what is Finder ? what : find.text('$what').last;
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await settle(tester);
}

/// 把輸入框裡的字換掉。[label] 是欄位的標籤。
Future<void> type(WidgetTester tester, String label, String text) async {
  final field = find.descendant(
    of: find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == 'ApFieldFrame',
      ),
    ),
    matching: find.byType(TextField),
  );
  await tester.enterText(field.last, text);
  await tester.pump();
}

/// 這顆按鈕現在能不能按。
bool enabled(WidgetTester tester, String label) =>
    tester
        .widget<TextButton>(
          find
              .ancestor(
                of: find.text(label).last,
                matching: find.byType(TextButton),
              )
              .first,
        )
        .onPressed !=
    null;

Finder has(String text) => find.textContaining(text);
