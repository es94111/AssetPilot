import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import 'card.dart';
import 'field.dart';
import 'money.dart';
import 'preferences.dart';

/// 設定頁的「漲跌顏色」一列：目前的選擇，加上實際顏色的例子。
class ApGainColorSetting extends StatelessWidget {
  const ApGainColorSetting({super.key});

  static String _label(ApGainColor color) =>
      trKey(color == ApGainColor.red ? 'uiAppGainRed' : 'uiAppGainGreen');

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ApGainColor>(
    valueListenable: gainColor,
    builder: (context, current, _) => ApRow(
      title: trKey('uiAppGainColor'),
      subtitle: _label(current),
      // 字放很大時只留文字，例子會把標題擠成直排。
      trailing: MediaQuery.textScalerOf(context).scale(10) >= 14
          ? null
          : const ExcludeSemantics(
              child: Wrap(
                spacing: 8,
                children: [
                  ApChange(percent: 1.2, tag: true),
                  ApChange(percent: -1.2, tag: true),
                ],
              ),
            ),
      chevron: true,
      onTap: () async {
        final picked = await apPickOption<ApGainColor>(
          context,
          title: trKey('uiAppGainColor'),
          value: current,
          options: [
            for (final color in ApGainColor.values)
              ApOption(color, _label(color)),
          ],
        );
        if (picked != null) await setGainColor(picked.value);
      },
    ),
  );
}
