import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';

/// 年度月表。
class InfoBoardScreen extends StatelessWidget {
  const InfoBoardScreen({super.key});

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('uiShellTabsYearly'),
    body: const SizedBox.shrink(),
  );
}
