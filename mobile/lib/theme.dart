import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'generated/design_tokens.dart';
import 'ui/page_transitions.dart';
import 'ui/palette.dart';
import 'ui/preferences.dart';

export 'generated/design_tokens.dart';
export 'ui/palette.dart';

// ── Design scales (theme-independent) ──────────────────────────

/// 4/8 點距系統。所有版面間距請由此取值，不要散落 magic number。
abstract final class ApSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// 與 Web 共用的圓角階梯。
abstract final class ApRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double pill = 999;

  static const BorderRadius rSm = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius rMd = BorderRadius.all(Radius.circular(md));
  static const BorderRadius rLg = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius rXl = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius circle = BorderRadius.all(Radius.circular(pill));
}

/// 動態時長與曲線。所有動畫一律由此取值，並尊重系統「減少動態」設定。
abstract final class ApMotion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration base = Duration(milliseconds: 220);
  static const Duration slow = Duration(milliseconds: 320);
  static const Duration stagger = Duration(milliseconds: 40);

  static const Curve easeOut = Curves.easeOutCubic;
  static const Curve easeIn = Curves.easeInCubic;
  static const Curve emphasized = Curves.easeInOutCubicEmphasized;
}

/// 尊重系統「減少動態效果」（無障礙）設定。
bool apReduceMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context);

// ── Semantic token extension ──────────────────────────────────

/// 舊頁面用的語意色。名稱保留，顏色全部來自 [ApPalette]。
///
/// 新的頁面請直接用 `context.ap`。支出是一般文字色、收入是藍色、
/// 股票漲跌是 up／down（預設紅漲綠跌，可在設定對調）。
@immutable
class AssetPilotTheme extends ThemeExtension<AssetPilotTheme> {
  /// 收入金額、正向現金流。
  final Color income;

  /// 支出金額、負向現金流。
  final Color expense;

  /// 股票未實現與已實現損益的正值。
  final Color profit;

  /// 股票未實現與已實現損益的負值。
  final Color loss;

  /// 警告、接近上限的預算。
  final Color warning;

  /// 弱化／過期資料。
  final Color stale;

  /// 淨額、總覽統計。
  final Color net;

  /// 成功狀態（toast、完成）。
  final Color success;

  /// 資訊提示。
  final Color info;

  /// 卡片及選單的柔和外框。
  final Color glassBorder;

  /// 輸入框、表頭等需要更明顯分隔的邊框。
  final Color borderStrong;

  /// 選取中的淡底。
  final Color glassTint;

  /// 卡片的陰影。
  final Color shadow;

  /// App 外層的背景。
  final List<Color> pageGradient;

  /// 分類圖的顏色，順序固定。
  final List<Color> chartPalette;

  const AssetPilotTheme({
    required this.income,
    required this.expense,
    required this.profit,
    required this.loss,
    required this.warning,
    required this.stale,
    required this.net,
    required this.success,
    required this.info,
    required this.glassBorder,
    required this.borderStrong,
    required this.glassTint,
    required this.shadow,
    required this.pageGradient,
    required this.chartPalette,
  });

  static AssetPilotTheme forBrightness(Brightness brightness) =>
      AssetPilotTheme.fromPalette(apPaletteFor(brightness), brightness);

  factory AssetPilotTheme.fromPalette(ApPalette p, Brightness brightness) =>
      AssetPilotTheme(
        income: p.income,
        expense: p.text,
        profit: p.up,
        loss: p.down,
        warning: p.warn,
        stale: p.text3,
        net: p.text,
        success: p.income,
        info: p.accentText,
        glassBorder: p.line,
        borderStrong: p.lineStrong,
        glassTint: p.accentSoft,
        shadow: brightness == Brightness.dark
            ? Colors.transparent
            : ApShadow.card.first.color,
        pageGradient: [p.bg, p.bg],
        chartPalette: p.categories,
      );

  @override
  AssetPilotTheme copyWith({
    Color? income,
    Color? expense,
    Color? profit,
    Color? loss,
    Color? warning,
    Color? stale,
    Color? net,
    Color? success,
    Color? info,
    Color? glassBorder,
    Color? borderStrong,
    Color? glassTint,
    Color? shadow,
    List<Color>? pageGradient,
    List<Color>? chartPalette,
  }) {
    return AssetPilotTheme(
      income: income ?? this.income,
      expense: expense ?? this.expense,
      profit: profit ?? this.profit,
      loss: loss ?? this.loss,
      warning: warning ?? this.warning,
      stale: stale ?? this.stale,
      net: net ?? this.net,
      success: success ?? this.success,
      info: info ?? this.info,
      glassBorder: glassBorder ?? this.glassBorder,
      borderStrong: borderStrong ?? this.borderStrong,
      glassTint: glassTint ?? this.glassTint,
      shadow: shadow ?? this.shadow,
      pageGradient: pageGradient ?? this.pageGradient,
      chartPalette: chartPalette ?? this.chartPalette,
    );
  }

  @override
  AssetPilotTheme lerp(covariant AssetPilotTheme? other, double t) {
    if (other == null) return this;
    List<Color> lerpList(List<Color> a, List<Color> b) => List.generate(
      a.length,
      (i) => Color.lerp(a[i], b[i % b.length], t) ?? a[i],
      growable: false,
    );
    return AssetPilotTheme(
      income: Color.lerp(income, other.income, t) ?? income,
      expense: Color.lerp(expense, other.expense, t) ?? expense,
      profit: Color.lerp(profit, other.profit, t) ?? profit,
      loss: Color.lerp(loss, other.loss, t) ?? loss,
      warning: Color.lerp(warning, other.warning, t) ?? warning,
      stale: Color.lerp(stale, other.stale, t) ?? stale,
      net: Color.lerp(net, other.net, t) ?? net,
      success: Color.lerp(success, other.success, t) ?? success,
      info: Color.lerp(info, other.info, t) ?? info,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t) ?? glassBorder,
      borderStrong:
          Color.lerp(borderStrong, other.borderStrong, t) ?? borderStrong,
      glassTint: Color.lerp(glassTint, other.glassTint, t) ?? glassTint,
      shadow: Color.lerp(shadow, other.shadow, t) ?? shadow,
      pageGradient: lerpList(pageGradient, other.pageGradient),
      chartPalette: lerpList(chartPalette, other.chartPalette),
    );
  }
}

/// 取得目前主題的語義 token。
AssetPilotTheme apTokens(BuildContext context) =>
    Theme.of(context).extension<AssetPilotTheme>() ??
    AssetPilotTheme.forBrightness(Theme.of(context).brightness);

/// 依亮度取得語義 token（無 context 時，例如主題建構中）。
AssetPilotTheme apTokensFor(Brightness brightness) =>
    AssetPilotTheme.forBrightness(brightness);

/// Select contrasting ink for percentage labels on custom category colors.
Color apChartLabelColor(Color slice) =>
    slice.computeLuminance() > 0.179 ? Colors.black : Colors.white;

/// 舊版 API 保留（測試與既有程式碼使用）：直接取得該亮度的語義 token。
@Deprecated('Use apTokensFor instead')
AssetPilotTheme assetPilotThemeFor(Brightness brightness) =>
    AssetPilotTheme.forBrightness(brightness);

// ── Typography helpers ────────────────────────────────────────

/// 數字與英文用 Barlow，中文字由 Noto Sans TC 補上。
const String apBodyFontFamily = 'Barlow';
const apFontFallback = ['Noto Sans TC'];

/// 系統列透明，依 App 主題選用可讀的前景。
SystemUiOverlayStyle apSystemOverlayStyle(Brightness brightness) {
  final iconBrightness = brightness == Brightness.dark
      ? Brightness.light
      : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarBrightness: brightness,
    statusBarIconBrightness: iconBrightness,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: iconBrightness,
    systemNavigationBarContrastEnforced: false,
  );
}

/// 金額／數字樣式：tabular figures 使多位數金額直向對齊、跳動最小。
/// 規範要求金額與表格數字一律等寬。
TextStyle apMoneyStyle(
  BuildContext context, {
  double? fontSize,
  FontWeight? fontWeight,
  Color? color,
  double? height,
}) {
  return TextStyle(
    fontSize: fontSize,
    fontWeight: fontWeight ?? FontWeight.w600,
    color: color,
    height: height,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

// ── Theme builder ─────────────────────────────────────────────

/// 主題的顏色全部來自 `shared/design/tokens.json`。
ThemeData buildAssetPilotTheme(Brightness brightness, {ApGainColor? gain}) {
  final isDark = brightness == Brightness.dark;
  final p = apPaletteFor(brightness, gain);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: p.accentText,
    onPrimary: p.onAccent,
    primaryContainer: p.accentSoft,
    onPrimaryContainer: p.accentText,
    secondary: p.text2,
    onSecondary: p.surface,
    secondaryContainer: p.surface2,
    onSecondaryContainer: p.text,
    tertiary: p.income,
    onTertiary: p.surface,
    tertiaryContainer: p.surface2,
    onTertiaryContainer: p.income,
    error: p.danger,
    onError: isDark ? p.bg : p.surface,
    errorContainer: p.dangerSoft,
    onErrorContainer: p.danger,
    surface: p.surface,
    onSurface: p.text,
    surfaceContainerLowest: p.surface,
    surfaceContainerLow: p.bg,
    surfaceContainer: p.surface2,
    surfaceContainerHigh: p.surface2,
    surfaceContainerHighest: p.line,
    onSurfaceVariant: p.text2,
    outline: p.lineStrong,
    outlineVariant: p.line,
    inverseSurface: ApPalette.dark.raised,
    onInverseSurface: ApPalette.dark.text,
    inversePrimary: ApPalette.dark.accentText,
    surfaceTint: Colors.transparent,
  );

  // 中文與英文數字的字型高度不同，上下平均分配行距才會落在同一條線上。
  TextStyle type(TextStyle base, [Color? color]) => base.copyWith(
    color: color ?? p.text,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
    fontFamily: apBodyFontFamily,
    fontFamilyFallback: apFontFallback,
  );

  const controlShape = RoundedRectangleBorder(borderRadius: ApRadius.rMd);
  final buttonText = type(ApType.body).copyWith(fontWeight: FontWeight.w600);
  OutlineInputBorder field(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: ApRadius.rMd,
        borderSide: BorderSide(color: color, width: width),
      );
  // 鍵盤移到按鈕上時的外框。
  WidgetStateProperty<BorderSide?> focusSide([BorderSide? normal]) =>
      WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? BorderSide(color: p.focus, width: 2)
            : states.contains(WidgetState.disabled) && normal != null
            ? BorderSide(color: p.line)
            : normal,
      );

  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bg,
    canvasColor: p.surface,
    fontFamily: apBodyFontFamily,
    fontFamilyFallback: apFontFallback,
    useMaterial3: true,
    extensions: [ApColors(p), AssetPilotTheme.fromPalette(p, brightness)],
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    splashFactory: InkRipple.splashFactory,
    pageTransitionsTheme: const ApPageTransitionsTheme(),
    focusColor: p.accentSoft,
    textTheme: TextTheme(
      displayLarge: type(ApType.hero),
      displayMedium: type(ApType.heroMobile),
      displaySmall: type(ApType.amountLarge),
      headlineLarge: type(ApType.amountLarge),
      headlineMedium: type(ApType.amountMid),
      headlineSmall: type(ApType.title),
      titleLarge: type(ApType.title),
      titleMedium: type(ApType.section),
      titleSmall: type(ApType.body).copyWith(fontWeight: FontWeight.w700),
      bodyLarge: type(ApType.row).copyWith(fontWeight: FontWeight.w400),
      bodyMedium: type(ApType.body),
      bodySmall: type(ApType.sub, p.text2),
      labelLarge: type(ApType.body).copyWith(fontWeight: FontWeight.w600),
      labelMedium: type(ApType.sub, p.text2),
      labelSmall: type(ApType.tiny, p.text2),
    ),
    iconTheme: IconThemeData(color: p.text2, size: 24),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      systemOverlayStyle: apSystemOverlayStyle(brightness),
      foregroundColor: p.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: type(ApType.title),
    ),
    cardTheme: CardThemeData(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(ApCorner.card)),
        side: isDark ? BorderSide(color: p.line) : BorderSide.none,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.raised,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(ApCorner.sheet)),
      ),
      titleTextStyle: type(ApType.title).copyWith(fontSize: 20, height: 1.4),
      contentTextStyle: type(ApType.body, p.text2),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.raised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(ApCorner.card)),
        side: isDark ? BorderSide(color: p.line) : BorderSide.none,
      ),
      textStyle: type(ApType.row),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: p.raised,
      surfaceTintColor: Colors.transparent,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: ApPalette.dark.raised,
        borderRadius: ApRadius.rSm,
      ),
      textStyle: type(ApType.sub, ApPalette.dark.text),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: p.accentText,
      selectionColor: p.accentText.withValues(alpha: .22),
      selectionHandleColor: p.accentText,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      contentPadding: const EdgeInsets.all(ApSpace.lg),
      labelStyle: type(ApType.body, p.text2),
      hintStyle: type(ApType.body, p.text3),
      helperStyle: type(ApType.sub, p.text2),
      errorStyle: type(ApType.sub, p.danger),
      errorMaxLines: 3,
      helperMaxLines: 3,
      border: field(p.lineStrong),
      enabledBorder: field(p.lineStrong),
      disabledBorder: field(p.line),
      focusedBorder: field(p.focus, 2),
      errorBorder: field(p.danger),
      focusedErrorBorder: field(p.danger, 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: controlShape,
        textStyle: buttonText,
        backgroundColor: p.accent,
        foregroundColor: p.onAccent,
        disabledBackgroundColor: p.surface2,
        disabledForegroundColor: p.text3,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: controlShape,
        foregroundColor: p.text,
        textStyle: buttonText,
      ).copyWith(side: focusSide(BorderSide(color: p.lineStrong))),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: controlShape,
        foregroundColor: p.accentText,
        textStyle: buttonText,
      ).copyWith(side: focusSide()),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: controlShape,
      ).copyWith(side: focusSide()),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: p.surface,
      selectedColor: p.accentSoft,
      checkmarkColor: p.accentText,
      labelStyle: type(ApType.sub),
      secondaryLabelStyle: type(ApType.sub, p.accentText),
      side: BorderSide(color: p.line),
      shape: controlShape,
      padding: const EdgeInsets.symmetric(
        horizontal: ApSpace.md,
        vertical: ApSpace.xs,
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: p.text2,
      titleTextStyle: type(ApType.row),
      subtitleTextStyle: type(ApType.sub, p.text2),
      contentPadding: const EdgeInsets.symmetric(horizontal: ApSpace.lg),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? p.onAccent : p.lineStrong,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? p.accent : p.surface2,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? p.accent : p.lineStrong,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: p.surface,
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(ApCorner.sheet),
        ),
      ),
      showDragHandle: true,
      dragHandleColor: p.lineStrong,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ApPalette.dark.raised,
      contentTextStyle: type(ApType.body, ApPalette.dark.text),
      actionTextColor: ApPalette.dark.accentText,
      closeIconColor: ApPalette.dark.text2,
      shape: const RoundedRectangleBorder(borderRadius: ApRadius.rMd),
      elevation: 0,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: p.accentSoft,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: p.text,
      unselectedLabelColor: p.text2,
      labelStyle: type(ApType.body).copyWith(fontWeight: FontWeight.w700),
      unselectedLabelStyle: type(ApType.body),
      indicatorColor: p.accentText,
      dividerColor: p.line,
    ),
    dividerTheme: DividerThemeData(color: p.line, space: 1, thickness: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: p.accentText,
      linearTrackColor: p.surface2,
      circularTrackColor: Colors.transparent,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: p.accent,
      foregroundColor: p.onAccent,
      elevation: 1,
      shape: const RoundedRectangleBorder(borderRadius: ApRadius.rLg),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: controlShape,
        side: BorderSide(color: p.lineStrong),
        selectedForegroundColor: p.accentText,
        selectedBackgroundColor: p.accentSoft,
      ),
    ),
  );
}
