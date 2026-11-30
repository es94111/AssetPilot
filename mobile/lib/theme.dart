import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

/// 與 Web 一致的圓角階梯：12、16、20、24 與膠囊。
abstract final class ApRadius {
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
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

/// 語義色 token：收支、淨額、損益、提示與玻璃質感表面。
///
/// 補充 [ColorScheme] 讓 income / expense / net / success / warning 等語義色
/// 在淺色與深色主題各自使用對比度足夠的色階（深色模式為去飽和的 tonal 色，
/// 不是反色）。金額一律使用語義色，不可任意替換（品牌規範：
/// 收入抹茶綠、支出莓果紅、淨值焦糖金。參照「網站配色風格.md」）。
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

  /// 玻璃卡片上的淡淡品牌染色（低透明度 primary）。
  final Color glassTint;

  /// 和紙與暖可可卡片的陰影。
  final Color shadow;

  /// 儀表板的櫻花莓果漸層，兩個主題共用。
  final List<Color> heroGradient;

  /// App 外層的奶霜和紙與暖可可背景。
  final List<Color> pageGradient;

  /// 類別圖表的主題色盤。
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
    required this.heroGradient,
    required this.pageGradient,
    required this.chartPalette,
  });

  static AssetPilotTheme forBrightness(Brightness brightness) {
    const hero = [Color(0xFF992E4B), apPrimarySolid, Color(0xFFC85272)];
    return brightness == Brightness.dark
        ? const AssetPilotTheme(
            income: Color(0xFF7DD3AE),
            expense: Color(0xFFF2949E),
            profit: Color(0xFF7DD3AE),
            loss: Color(0xFFF2949E),
            warning: Color(0xFFF0C078),
            stale: Color(0xFFB5A19D),
            net: Color(0xFFEAB86E),
            success: Color(0xFF7DD3AE),
            info: Color(0xFFF09AB0),
            glassBorder: Color(0x1CF5EBE8),
            borderStrong: Color(0xFF4F4046),
            glassTint: Color(0x26F09AB0),
            shadow: Color(0x5C0A0507),
            heroGradient: hero,
            pageGradient: [Color(0xFF191416), Color(0xFF191416)],
            chartPalette: [
              Color(0xFFF09AB0),
              Color(0xFF7DD3AE),
              Color(0xFFEAB86E),
              Color(0xFFC8B6FF),
              Color(0xFF82B4F8),
              Color(0xFFFF9EBB),
              Color(0xFF98DEC0),
              Color(0xFFF2949E),
              Color(0xFFB5D68D),
              Color(0xFFF5B895),
            ],
          )
        : const AssetPilotTheme(
            income: Color(0xFF1F6F54),
            expense: Color(0xFFBD3B4B),
            profit: Color(0xFF1F6F54),
            loss: Color(0xFFBD3B4B),
            warning: Color(0xFF85480D),
            stale: Color(0xFF786366),
            net: Color(0xFF8C581A),
            success: Color(0xFF1F6F54),
            info: apPrimarySolid,
            glassBorder: Color(0x1738282B),
            borderStrong: Color(0xFFDCC5BD),
            glassTint: Color(0x1ABD3F60),
            shadow: Color(0x12603842),
            heroGradient: hero,
            pageGradient: [Color(0xFFFDF8F3), Color(0xFFF8EFE7)],
            chartPalette: [
              Color(0xFFBD3F60),
              Color(0xFF1F6F54),
              Color(0xFFC97A2B),
              Color(0xFF7B5EA7),
              Color(0xFF3D7AB5),
              Color(0xFFD96B86),
              Color(0xFF4A9B7F),
              Color(0xFFB56576),
              Color(0xFF6D8A4E),
              Color(0xFFE08E6D),
            ],
          );
  }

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
    List<Color>? heroGradient,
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
      heroGradient: heroGradient ?? this.heroGradient,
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
      heroGradient: lerpList(heroGradient, other.heroGradient),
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

/// 與 Web 共用的字型。繁體中文由系統字型接續。
const String apDisplayFontFamily = 'Quicksand';
const String apBodyFontFamily = 'Nunito';

/// 雙主題皆使用莓果色實心主按鈕。
const apPrimarySolid = Color(0xFFB83D5D);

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

/// 奶霜和紙與暖可可夜配色，對應 Web 的 app/globals.css。
ThemeData buildAssetPilotTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final tokens = apTokensFor(brightness);
  final surface = isDark ? const Color(0xFF231C1F) : const Color(0xFFFFFCF8);
  final primary = isDark ? const Color(0xFFF09AB0) : const Color(0xFFBD3F60);
  final text = isDark ? const Color(0xFFF5EBE8) : const Color(0xFF38282B);
  final subtle = isDark ? const Color(0xFF2D2428) : const Color(0xFFF7EDE5);
  final primaryContainer = isDark
      ? Color.alphaBlend(tokens.glassTint, surface)
      : const Color(0xFFFDEEF2);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: primary,
    onPrimary: isDark ? surface : Colors.white,
    primaryContainer: primaryContainer,
    onPrimaryContainer: isDark ? primary : apPrimarySolid,
    secondary: tokens.net,
    onSecondary: isDark ? surface : Colors.white,
    secondaryContainer: isDark
        ? const Color(0xFF2E2417)
        : const Color(0xFFFCF2DF),
    onSecondaryContainer: tokens.net,
    tertiary: tokens.income,
    onTertiary: isDark ? surface : Colors.white,
    tertiaryContainer: isDark
        ? const Color(0xFF1A2C24)
        : const Color(0xFFEAF5EE),
    onTertiaryContainer: tokens.income,
    error: tokens.expense,
    onError: isDark ? surface : Colors.white,
    errorContainer: isDark ? const Color(0xFF311D21) : const Color(0xFFFDEEF0),
    onErrorContainer: tokens.expense,
    surface: surface,
    onSurface: text,
    surfaceContainerLowest: surface,
    surfaceContainerLow: tokens.pageGradient.first,
    surfaceContainer: isDark ? subtle : tokens.pageGradient.last,
    surfaceContainerHigh: subtle,
    surfaceContainerHighest: isDark
        ? const Color(0xFF3D3136)
        : const Color(0xFFF1E2DA),
    onSurfaceVariant: isDark
        ? const Color(0xFFCBB9B5)
        : const Color(0xFF6B5659),
    outline: tokens.borderStrong,
    outlineVariant: isDark ? const Color(0xFF3D3136) : const Color(0xFFEADAD4),
    inverseSurface: isDark ? const Color(0xFFF5EBE8) : const Color(0xFF38282B),
    onInverseSurface: isDark
        ? const Color(0xFF38282B)
        : const Color(0xFFF5EBE8),
    inversePrimary: isDark ? apPrimarySolid : const Color(0xFFF09AB0),
    shadow: Colors.black,
    scrim: Colors.black,
    surfaceTint: primary,
  );

  const pillShape = StadiumBorder();
  const fieldRadius = ApRadius.rSm;

  TextStyle titleStyle({double? size, FontWeight? weight}) => TextStyle(
    fontSize: size,
    fontWeight: weight ?? FontWeight.w700,
    color: scheme.onSurface,
    height: 1.25,
    fontFamily: apDisplayFontFamily,
  );

  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: tokens.pageGradient.first,
    fontFamily: apBodyFontFamily,
    useMaterial3: true,
    extensions: [tokens],
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    splashFactory: InkRipple.splashFactory,
    textTheme: TextTheme(
      displaySmall: titleStyle(size: 34),
      headlineMedium: titleStyle(size: 26),
      headlineSmall: titleStyle(size: 22),
      titleLarge: titleStyle(size: 19),
      titleMedium: titleStyle(size: 16),
      titleSmall: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: scheme.onSurface,
        height: 1.25,
      ),
      bodyLarge: TextStyle(color: scheme.onSurface, height: 1.45),
      bodyMedium: TextStyle(color: scheme.onSurface, height: 1.4),
      bodySmall: TextStyle(color: scheme.onSurfaceVariant, height: 1.35),
      labelLarge: TextStyle(
        color: scheme.onSurface,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
      ),
      labelMedium: TextStyle(
        color: scheme.onSurfaceVariant,
        fontWeight: FontWeight.w500,
      ),
      labelSmall: TextStyle(
        color: scheme.onSurfaceVariant,
        fontWeight: FontWeight.w500,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      systemOverlayStyle: apSystemOverlayStyle(brightness),
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 21,
        fontWeight: FontWeight.w700,
        fontFamily: apDisplayFontFamily,
        // 中文不套負字距（品牌規範）；負字距只限拉丁 display 標題。
        height: 1.25,
      ),
    ),
    cardTheme: CardThemeData(
      color: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: ApRadius.rLg,
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: ApRadius.rXl),
      titleTextStyle: titleStyle(size: 22),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: scheme.primary,
      selectionColor: scheme.primary.withValues(alpha: .22),
      selectionHandleColor: scheme.primary,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surface,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: ApSpace.lg,
        vertical: ApSpace.lg,
      ),
      border: OutlineInputBorder(borderRadius: fieldRadius),
      enabledBorder: OutlineInputBorder(
        borderRadius: fieldRadius,
        borderSide: BorderSide(color: tokens.borderStrong),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: fieldRadius,
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: fieldRadius,
        borderSide: BorderSide(color: scheme.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: fieldRadius,
        borderSide: BorderSide(color: scheme.error, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: apPrimarySolid,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: pillShape,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: pillShape,
        side: BorderSide(color: scheme.outline),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: pillShape,
        foregroundColor: scheme.primary,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      selectedColor: scheme.primaryContainer,
      labelStyle: TextStyle(color: scheme.onSurface, fontSize: 12),
      secondaryLabelStyle: TextStyle(color: scheme.onPrimaryContainer),
      side: BorderSide(color: tokens.glassBorder),
      shape: pillShape,
      padding: const EdgeInsets.symmetric(
        horizontal: ApSpace.md,
        vertical: ApSpace.xs,
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: scheme.onSurfaceVariant,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 15,
        fontWeight: FontWeight.w500,
      ),
      subtitleTextStyle: TextStyle(
        color: scheme.onSurfaceVariant,
        fontSize: 13,
        height: 1.35,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: ApSpace.lg),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Colors.white
            : scheme.outline,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? apPrimarySolid
            : scheme.surfaceContainerHighest,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: scheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(ApRadius.xl)),
      ),
      showDragHandle: true,
      dragHandleColor: scheme.outline,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: ApRadius.rMd),
      elevation: 2,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: scheme.primaryContainer,
      height: 72,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11.5,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? scheme.onPrimaryContainer
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surface,
      elevation: 0,
      indicatorColor: scheme.primaryContainer,
      useIndicator: true,
      selectedIconTheme: IconThemeData(color: scheme.onPrimaryContainer),
      unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
      selectedLabelTextStyle: TextStyle(
        color: scheme.onPrimaryContainer,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelTextStyle: TextStyle(color: scheme.onSurfaceVariant),
    ),
    dividerTheme: DividerThemeData(
      color: tokens.glassBorder,
      space: 1,
      thickness: 1,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.surfaceContainerHighest,
      circularTrackColor: scheme.surfaceContainerHighest,
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: apPrimarySolid,
      foregroundColor: Colors.white,
      elevation: 3,
      shape: pillShape,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: pillShape,
        side: BorderSide(color: scheme.outlineVariant),
        selectedForegroundColor: scheme.onPrimaryContainer,
        selectedBackgroundColor: scheme.primaryContainer,
      ),
    ),
  );
}
