import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/ui.dart';

/// 卡片標題右邊的「＋ 新增」。放在 [ApCardHeader.trailing]，字很大時會換到標題下面。
class PlanAdd extends StatelessWidget {
  const PlanAdd({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => _Flush(
    child: ApButton.text(
      icon: ApIcons.plus,
      label: label,
      onPressed: onPressed,
    ),
  );
}

/// 不算按鈕左右各 12 的內距，字放右邊時和下面的金額對齊，換行後和標題對齊。
class _Flush extends SingleChildRenderObjectWidget {
  const _Flush({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFlush();
}

class _RenderFlush extends RenderShiftedBox {
  _RenderFlush() : super(null);

  static const _inset = 12.0;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final size = child!.getDryLayout(_loose(constraints));
    return constraints.constrain(Size(size.width - _inset * 2, size.height));
  }

  @override
  void performLayout() {
    final box = child!..layout(_loose(constraints), parentUsesSize: true);
    size = constraints.constrain(
      Size(box.size.width - _inset * 2, box.size.height),
    );
    (box.parentData! as BoxParentData).offset = const Offset(-_inset, 0);
  }

  BoxConstraints _loose(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: constraints.maxWidth + _inset * 2);
}
