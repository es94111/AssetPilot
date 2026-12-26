import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';

/// 對帳。[accountId] 有給時先選好那個帳戶。
class ReconciliationScreen extends StatelessWidget {
  const ReconciliationScreen({super.key, this.accountId});

  final String? accountId;

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('uiAppMoreReconcile'),
    body: const SizedBox.shrink(),
  );
}
