import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';

enum LegalDocument { privacy, terms }

/// 隱私權政策或服務條款。登入前也打得開。
class LegalScreen extends StatelessWidget {
  const LegalScreen(this.document, {super.key});

  final LegalDocument document;

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: switch (document) {
      LegalDocument.privacy => trKey('uiShellMorePrivacy'),
      LegalDocument.terms => trKey('uiShellMoreTerms'),
    },
    body: const SizedBox.shrink(),
  );
}
