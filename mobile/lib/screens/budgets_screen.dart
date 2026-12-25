import 'package:material_ui/material_ui.dart';

import 'plan/plan_screen.dart';

/// 「規劃」打開在預算。
class BudgetsScreen extends StatelessWidget {
  const BudgetsScreen({super.key});

  @override
  Widget build(BuildContext context) => const PlanScreen(tab: PlanTab.budget);
}
