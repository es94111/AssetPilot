import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';

/// 匯入匯出、個人資料包；管理員另外有整站與雲端備份。
class TransferScreen extends StatelessWidget {
  const TransferScreen({super.key});

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('uiShellTabsTransfer'),
    body: const SizedBox.shrink(),
  );
}
