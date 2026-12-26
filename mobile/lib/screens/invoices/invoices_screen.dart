import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';

/// 發票。
class InvoicesScreen extends StatelessWidget {
  const InvoicesScreen({super.key});

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('featuresInvoicesTitle'),
    body: const SizedBox.shrink(),
  );
}
