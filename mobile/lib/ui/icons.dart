import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:lucide_icons_flutter/lucide_icons_500.dart';

/// 全 App 的圖示。名稱和 lucide.dev 相同，改成小駝峰：`receipt-text` 是
/// `ApIcons.receiptText`。
///
/// 每個圖示都是常數，正式版建置時 Flutter 只留下用到的字形。所以不能在執行時
/// 自己組 `IconData`，要用名稱對照時寫成常數表（見 `category_table.dart`）。
typedef ApIcons = LucideIcons300;

/// 粗線版，只給導覽列選取中的項目。
typedef ApIconsBold = LucideIcons500;
