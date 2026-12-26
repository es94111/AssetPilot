import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import 'admin_attention.dart';
import 'admin_words.dart';

/// 寄信服務。
class EmailSection extends StatelessWidget {
  const EmailSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: sectionName(AdminSection.email),
    body: const SizedBox.shrink(),
  );
}
