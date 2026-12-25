import 'package:assetpilot/app.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/screens/transaction_form_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // 測試環境沒有手機的加密儲存。
  setUp(() => OfflineDraftStore.overrideBackend = {});
  tearDown(() => OfflineDraftStore.overrideBackend = null);

  testWidgets('iOS 點擊記帳表單留白時收起鍵盤', (tester) async {
    await http.runWithClient(
      () async {
        await tester.pumpWidget(const AssetPilotApp());
        tester
            .state<NavigatorState>(find.byType(Navigator))
            .push<void>(
              MaterialPageRoute(builder: (_) => const TransactionFormScreen()),
            );
        await tester.pumpAndSettle();

        // 金額有自己的數字鍵，打開時不能跳出系統鍵盤。
        expect(tester.testTextInput.isVisible, isFalse);
        await tester.tap(find.byKey(const ValueKey('add-note')));
        await tester.pumpAndSettle();

        // 系統鍵盤占掉下半部，面板變矮就要捲動。
        tester.view.viewInsets = FakeViewPadding(
          bottom: 465 * tester.view.devicePixelRatio,
        );
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();

        final amount = find.byType(TextField);
        await tester.tap(amount);
        await tester.pump();
        expect(tester.testTextInput.isVisible, isTrue);
        await tester.enterText(amount, '123');
        await tester.pump();

        final form = tester.getRect(
          find
              .ancestor(
                of: amount,
                matching: find.byType(SingleChildScrollView),
              )
              .first,
        );
        final blank = Offset(form.left + 8, tester.getCenter(amount).dy);
        await tester.timedDragFrom(
          blank,
          const Offset(0, -64),
          const Duration(milliseconds: 320),
        );
        await tester.pumpAndSettle();
        expect(tester.getCenter(amount).dy, lessThan(blank.dy));
        expect(tester.testTextInput.isVisible, isTrue);

        await tester.tapAt(blank);
        await tester.pump();
        expect(tester.testTextInput.isVisible, isFalse);

        await tester.ensureVisible(amount);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(amount).controller!.text, '123');
        await tester.tap(amount);
        await tester.pump();
        expect(tester.testTextInput.isVisible, isTrue);
      },
      () => MockClient((request) async {
        expect(request.method, 'GET');
        expect(
          request.url.path,
          anyOf(
            '/api/accounts',
            '/api/categories',
            '/api/transactions',
            '/api/home',
          ),
        );
        return http.Response('[]', 200);
      }),
    );
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
}
