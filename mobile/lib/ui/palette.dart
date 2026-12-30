import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import 'preferences.dart';

/// 把 [ApPalette] 掛在主題上。頁面用 `context.ap.accentText` 取色。
@immutable
class ApColors extends ThemeExtension<ApColors> {
  const ApColors(this.palette);

  final ApPalette palette;

  @override
  ApColors copyWith({ApPalette? palette}) => ApColors(palette ?? this.palette);

  @override
  ApColors lerp(covariant ApColors? other, double t) => other == null
      ? this
      : ApColors(ApPalette.lerp(palette, other.palette, t));
}

extension ApContext on BuildContext {
  /// 目前主題的顏色。每個名稱的用途寫在 `shared/design/tokens.json`。
  ApPalette get ap {
    final theme = Theme.of(this);
    return theme.extension<ApColors>()?.palette ??
        apPaletteFor(theme.brightness);
  }
}

/// 指定亮度與漲跌顏色的整組顏色。漲跌對調時只交換 up、down 與它們的底色。
ApPalette apPaletteFor(Brightness brightness, [ApGainColor? gain]) {
  final base = brightness == Brightness.dark ? ApPalette.dark : ApPalette.light;
  return (gain ?? gainColor.value) == ApGainColor.red ? base : _swapGain(base);
}

// tokens.json 新增顏色後，這裡會少一個必填欄位而編譯不過，照樣補一行即可。
ApPalette _swapGain(ApPalette p) => ApPalette(
  bg: p.bg,
  surface: p.surface,
  surface2: p.surface2,
  raised: p.raised,
  line: p.line,
  lineStrong: p.lineStrong,
  text: p.text,
  text2: p.text2,
  text3: p.text3,
  accent: p.accent,
  accentText: p.accentText,
  onAccent: p.onAccent,
  accentSoft: p.accentSoft,
  fresh: p.fresh,
  income: p.income,
  expenseChart: p.expenseChart,
  up: p.down,
  upSoft: p.downSoft,
  down: p.up,
  downSoft: p.upSoft,
  warn: p.warn,
  warnSoft: p.warnSoft,
  danger: p.danger,
  dangerSoft: p.dangerSoft,
  dangerSolid: p.dangerSolid,
  focus: p.focus,
  cat1: p.cat1,
  cat2: p.cat2,
  cat3: p.cat3,
  cat4: p.cat4,
  cat5: p.cat5,
  cat6: p.cat6,
  cat7: p.cat7,
  cat8: p.cat8,
  cat9: p.cat9,
  cat10: p.cat10,
  catOther: p.catOther,
  pageTint: p.pageTint,
  planeLine: p.planeLine,
);
