import 'package:material_ui/material_ui.dart';

import 'plan/plan_screen.dart';

/// 「規劃」打開在固定收支。
class RecurringScreen extends StatelessWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const PlanScreen(tab: PlanTab.recurring);
}
