import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import 'admin_attention.dart';
import 'admin_words.dart';

/// 付款通知的 AI 辨識。
class AiSection extends StatelessWidget {
  const AiSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: sectionName(AdminSection.ai),
    body: const SizedBox.shrink(),
  );
}
