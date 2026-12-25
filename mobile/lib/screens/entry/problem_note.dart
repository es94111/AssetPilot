import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';
import 'login_problem.dart';

/// 沒有成功：先說原因，再說下一步。底色不透明，放在天空上也讀得清楚。
class ProblemNote extends StatelessWidget {
  const ProblemNote({
    super.key,
    required this.title,
    required this.hint,
    this.action,
  });

  ProblemNote.login(LoginProblem problem, {super.key})
    : title = problem.title,
      hint = problem.hint,
      action = null;

  final String title;
  final String hint;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Color.alphaBlend(p.dangerSoft, p.surface),
        borderRadius: BorderRadius.circular(ApCorner.control),
        border: Border.all(color: p.danger),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(ApIcons.circleAlert, size: 20, color: p.danger),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: ApType.row.copyWith(
                          color: p.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(hint, style: ApType.body.copyWith(color: p.text2)),
                    ],
                  ),
                ),
                if (action != null) ...[const SizedBox(height: 8), action!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
