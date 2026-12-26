import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import 'admin_attention.dart';
import 'admin_words.dart';

/// 加密金鑰。
class KeysSection extends StatelessWidget {
  const KeysSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: sectionName(AdminSection.keys),
    body: const SizedBox.shrink(),
  );
}
