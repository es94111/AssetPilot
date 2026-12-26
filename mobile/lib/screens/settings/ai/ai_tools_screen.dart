import 'package:material_ui/material_ui.dart';

import '../../../l10n.dart';
import '../../../ui/ui.dart';

/// AI 工具（MCP）的連線與憑證。
class AiToolsScreen extends StatelessWidget {
  const AiToolsScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      ApScaffold(title: trKey('uiShellTabsAi'), body: const SizedBox.shrink());
}
