import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import 'admin_attention.dart';
import 'admin_words.dart';

/// 整站與雲端備份。
class BackupSection extends StatelessWidget {
  const BackupSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: sectionName(AdminSection.backup),
    body: const SizedBox.shrink(),
  );
}
