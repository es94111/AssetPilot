import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import 'admin_attention.dart';
import 'admin_words.dart';

/// 操作紀錄。
class AuditSection extends StatelessWidget {
  const AuditSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: sectionName(AdminSection.audit),
    body: const SizedBox.shrink(),
  );
}
