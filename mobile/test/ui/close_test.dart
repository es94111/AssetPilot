// apClose 只關自己：在最上面時和平常一樣關，被蓋住時只拿掉自己，已經關掉的不會再關到別頁。
import 'dart:async';

import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late BuildContext form;
  late NavigatorState navigator;
  Object? result;

  /// 打開一個自己擋住返回的表單，就像送出途中的那些頁面。
  Future<void> open(WidgetTester tester) async {
    result = '還沒關';
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('主畫面'))),
    );
    navigator = tester.state(find.byType(Navigator));
    unawaited(
      navigator
          .push<Object?>(
            MaterialPageRoute(
              builder: (_) => PopScope(
                canPop: false,
                child: Builder(
                  builder: (context) {
                    form = context;
                    return const Scaffold(body: Text('表單'));
                  },
                ),
              ),
            ),
          )
          .then((value) => result = value),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('在最上面時有關閉的動畫，結果交給上一頁', (tester) async {
    await open(tester);
    apClose(form, 7);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(result, 7);
    expect(find.text('表單'), findsOneWidget);

    // 動畫還在跑時再關一次，不能關到主畫面。
    apClose(form, 8);
    await tester.pumpAndSettle();
    expect(result, 7);
    expect(find.text('表單'), findsNothing);
    expect(find.text('主畫面'), findsOneWidget);
  });

  testWidgets('被別頁蓋住時只關自己', (tester) async {
    await open(tester);
    unawaited(
      navigator.push<void>(
        MaterialPageRoute(builder: (_) => const Scaffold(body: Text('通知'))),
      ),
    );
    await tester.pumpAndSettle();
    apClose(form, 7);
    await tester.pumpAndSettle();
    expect(result, 7);
    expect(find.text('通知'), findsOneWidget);
    expect(find.text('表單', skipOffstage: false), findsNothing);
    apClose(form, 8);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('主畫面'), findsOneWidget);
    expect(navigator.canPop(), isFalse);
  });
}
