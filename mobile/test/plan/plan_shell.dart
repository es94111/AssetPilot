// 截圖用的外框和比較長、比較寬的裝置。
import 'package:assetpilot/screens/plan/plan_screen.dart';
import 'package:assetpilot/ui/shell.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';

/// 一張看完整頁。
const longIos = Device('full', TargetPlatform.iOS, Size(393, 1900), 59, 34);
const longNarrow = Device(
  'w360-full',
  TargetPlatform.android,
  Size(360, 3600),
  32,
  24,
);
const padWide = Device('pad-wide', TargetPlatform.iOS, Size(1112, 834), 24, 20);
const phoneWide = Device('ios-wide', TargetPlatform.iOS, Size(852, 393), 0, 21);

/// 和 App 一樣放在導覽列裡面。
class PlanShell extends StatefulWidget {
  const PlanShell(this.tab, {super.key});

  final PlanTab tab;

  @override
  State<PlanShell> createState() => _ShellState();
}

class _ShellState extends State<PlanShell> {
  final _navigators = {
    for (final id in apSectionIds) id: GlobalKey<NavigatorState>(),
  };

  @override
  Widget build(BuildContext context) => ApShell(
    selected: 'home',
    pinned: const ['transactions', 'stocks'],
    navigators: _navigators,
    pageBuilder: (id) =>
        id == 'home' ? PlanScreen(tab: widget.tab) : const SizedBox(),
    onSelected: (_) {},
    onAdd: (_) {},
  );
}

/// iPhone 的確認視窗用系統字型，測試環境沒有，改用打包的字型畫。
Future<void> loadSystemFont() async {
  for (final family in ['CupertinoSystemText', 'CupertinoSystemDisplay']) {
    final loader = FontLoader(family)
      ..addFont(rootBundle.load('assets/fonts/NotoSansTC.ttf'));
    await loader.load();
  }
}
