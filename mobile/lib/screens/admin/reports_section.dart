import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import 'admin_attention.dart';
import 'admin_words.dart';

/// 所有人的定期報表。
class ReportsSection extends StatelessWidget {
  const ReportsSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: sectionName(AdminSection.reports),
    body: const SizedBox.shrink(),
  );
}
