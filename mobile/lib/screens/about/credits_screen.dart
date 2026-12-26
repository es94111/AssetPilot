import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';

/// 資料來源與授權。
class CreditsScreen extends StatelessWidget {
  const CreditsScreen({super.key});

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('uiShellMoreCredits'),
    body: const SizedBox.shrink(),
  );
}
