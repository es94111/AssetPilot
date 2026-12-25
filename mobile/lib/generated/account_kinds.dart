// 由 tools/generate-design-tokens.mjs 從 shared/design/account-kinds.json 產生，不要手改。
import 'package:flutter/widgets.dart' show Color, IconData, immutable;

import '../ui/icons.dart';
import 'design_tokens.dart';

/// 帳戶種類的分組、圖示與顏色，和網頁相同。
@immutable
class ApAccountKind {
  const ApAccountKind({
    required this.id,
    required this.group,
    required this.iconName,
    required this.icon,
    required this.tone,
  });

  /// 帳戶的 `category`。
  final String id;

  /// [accountGroupIds] 其中一個。停用的信用卡不看這裡，一律是 `inactive`。
  final String group;

  /// Lucide 的名稱，例如 `credit-card`。
  final String iconName;
  final IconData icon;

  /// 1～10 是分類色，0 是「其他」。
  final int tone;

  Color color(ApPalette palette) =>
      tone == 0 ? palette.catOther : palette.categories[tone - 1];
}

/// 清單的分組，順序就是畫面的順序。
const accountGroupIds = ['cash', 'cards', 'securities', 'other', 'inactive'];

/// 順序就是選單與清單的順序。
const accountKinds = [
  ApAccountKind(
    id: 'bank',
    group: 'cash',
    iconName: 'landmark',
    icon: ApIcons.landmark,
    tone: 9,
  ),
  ApAccountKind(
    id: 'cash',
    group: 'cash',
    iconName: 'banknote',
    icon: ApIcons.banknote,
    tone: 7,
  ),
  ApAccountKind(
    id: 'virtual_wallet',
    group: 'cash',
    iconName: 'smartphone',
    icon: ApIcons.smartphone,
    tone: 2,
  ),
  ApAccountKind(
    id: 'credit_card',
    group: 'cards',
    iconName: 'credit-card',
    icon: ApIcons.creditCard,
    tone: 4,
  ),
  ApAccountKind(
    id: 'securities',
    group: 'securities',
    iconName: 'chart-line',
    icon: ApIcons.chartLine,
    tone: 1,
  ),
];

/// 舊資料裡不認得的種類。
const otherAccountKind = ApAccountKind(
  id: 'other',
  group: 'other',
  iconName: 'circle-ellipsis',
  icon: ApIcons.circleEllipsis,
  tone: 0,
);

ApAccountKind accountKindOf(String category) => accountKinds.firstWhere(
  (kind) => kind.id == category,
  orElse: () => otherAccountKind,
);
