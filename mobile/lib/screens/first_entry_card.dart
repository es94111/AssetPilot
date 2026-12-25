import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../ui/ui.dart';

/// 新帳號的首頁與交易頁只有這一張大卡：記一筆，或匯入以前的紀錄。
///
/// 檢視者不能記帳，[onAdd] 和 [onImport] 都是 null，只說還沒有。
class FirstEntryCard extends StatelessWidget {
  const FirstEntryCard({
    super.key,
    required this.title,
    this.onAdd,
    this.onImport,
  });

  final String title;
  final VoidCallback? onAdd;
  final VoidCallback? onImport;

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
                'assets/brand/empty.svg',
                width: 120,
                height: 120,
                excludeFromSemantics: true,
              ),
              const SizedBox(height: 16),
              Text(title, style: ApType.section, textAlign: TextAlign.center),
              if (onImport != null) ...[
                const SizedBox(height: 4),
                Text(
                  trKey('uiHomeWelcomeHint'),
                  style: ApType.body.copyWith(color: p.text2),
                  textAlign: TextAlign.center,
                ),
              ],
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
                  icon: ApIcons.externalLink,
                  onPressed: onImport,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
