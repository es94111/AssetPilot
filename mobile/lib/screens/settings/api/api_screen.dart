import 'package:material_ui/material_ui.dart';

import '../../../l10n.dart';
import '../../../ui/ui.dart';

/// API Token 與 Webhook。
class ApiIntegrationScreen extends StatelessWidget {
  const ApiIntegrationScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      ApScaffold(title: trKey('uiShellTabsApi'), body: const SizedBox.shrink());
}
