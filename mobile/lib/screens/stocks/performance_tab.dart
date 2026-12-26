import 'package:material_ui/material_ui.dart';

import 'invest_store.dart';

/// 投資績效。
class PerformanceTab extends StatelessWidget {
  const PerformanceTab({super.key, required this.store});

  final InvestStore store;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
