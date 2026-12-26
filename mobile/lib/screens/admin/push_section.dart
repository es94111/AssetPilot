import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import 'admin_attention.dart';
import 'admin_words.dart';

/// 通知服務的金鑰。
class PushSection extends StatelessWidget {
  const PushSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: sectionName(AdminSection.push),
    body: const SizedBox.shrink(),
  );
}
