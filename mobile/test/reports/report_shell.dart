// 把一頁放進 App 的導覽列裡，截圖才和實際看到的一樣。
import 'package:assetpilot/ui/shell.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/shots.dart';

export '../plan/plan_shell.dart' hide PlanShell;
export '../ui/shots.dart';

/// 最寬的手機。
const big430 = Device('w430', TargetPlatform.android, Size(430, 932), 40, 24);

class PageShell extends StatefulWidget {
  const PageShell(this.page, {super.key});

  final Widget page;

  @override
  State<PageShell> createState() => _PageShellState();
}

class _PageShellState extends State<PageShell> {
  final _navigators = {
    for (final id in apSectionIds) id: GlobalKey<NavigatorState>(),
  };

  @override
  Widget build(BuildContext context) => ApShell(
    selected: 'home',
    pinned: const ['transactions', 'stocks'],
    navigators: _navigators,
    pageBuilder: (id) => id == 'home' ? widget.page : const SizedBox(),
    onSelected: (_) {},
    onAdd: (_) {},
  );
}
