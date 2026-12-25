// 分頁放不下時，選中的那一個要完整看得到。
import 'package:assetpilot/theme.dart';
import 'package:assetpilot/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('選中的分頁捲到看得到的地方，外面的頁面不動', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const labels = ['預算', '目標與貸款', '固定收支', '沒有設預算的分類'];
    final page = ScrollController();
    addTearDown(page.dispose);
    var index = 3;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAssetPilotTheme(Brightness.light),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2),
          ),
          child: Material(
            child: ListView(
              controller: page,
              children: [
                StatefulBuilder(
                  builder: (context, setState) {
                    update = setState;
                    return ApTabs(
                      labels: labels,
                      index: index,
                      onChanged: (_) {},
                    );
                  },
                ),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      ),
    );

    Rect tab(int i) => tester.getRect(find.text(labels[i]).last);
    for (final next in [2, 0, 1]) {
      update(() => index = next);
      await tester.pumpAndSettle();
      expect(tab(next).left, greaterThanOrEqualTo(0), reason: labels[next]);
      expect(tab(next).right, lessThanOrEqualTo(320), reason: labels[next]);
    }
    expect(page.offset, 0);
  });
}
