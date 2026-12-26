import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';

/// 報表的熱力圖。
class ReportHeatmapScreen extends StatelessWidget {
  const ReportHeatmapScreen({super.key});

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('uiReportsViewHeatmap'),
    body: const SizedBox.shrink(),
  );
}
