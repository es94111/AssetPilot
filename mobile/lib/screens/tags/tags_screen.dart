import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';

/// 標籤。
class TagsScreen extends StatelessWidget {
  const TagsScreen({super.key});

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('uiShellTabsTags'),
    body: const SizedBox.shrink(),
  );
}
