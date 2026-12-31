import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../ui/ui.dart';

/// 還沒有人記帳的帳本，首頁與交易頁只有這一張大卡：記一筆，或匯入以前的紀錄。
/// 個人帳本的首頁改用 `HomeStartCard` 帶著記第一筆。
///
/// 檢視者不能記帳，[onAdd] 和 [onImport] 都是 null，只說還沒有。
class FirstEntryCard extends StatelessWidget {
  const FirstEntryCard({
    super.key,
    required this.title,
    required this.hint,
    this.onAdd,
    this.onImport,
    this.onGuide,
  });

  final String title, hint;
  final VoidCallback? onAdd;
  final VoidCallback? onImport;

  /// 打開使用教學。只能看的人也可以。
  final VoidCallback? onGuide;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return ApCard(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SvgPicture.asset(
                'assets/brand/pilot.svg',
                width: 120,
                height: 120,
                excludeFromSemantics: true,
              ),
              const SizedBox(height: 16),
              Text(title, style: ApType.section, textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(
                hint,
                style: ApType.body.copyWith(color: p.text2),
                textAlign: TextAlign.center,
              ),
              if (onAdd != null) ...[
                const SizedBox(height: 20),
                ApButton(
                  label: trKey('mobileLegacyAddTransaction'),
                  icon: ApIcons.plus,
                  large: true,
                  onPressed: onAdd,
                ),
              ],
              if (onImport != null) ...[
                const SizedBox(height: 8),
                ApButton.text(
                  label: trKey('uiHomeWelcomeImport'),
                  icon: ApIcons.download,
                  onPressed: onImport,
                ),
              ],
              if (onGuide != null) ...[
                const SizedBox(height: 4),
                ApButton.text(
                  label: trKey('uiGuideTitle'),
                  icon: ApIcons.bookOpen,
                  onPressed: onGuide,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
