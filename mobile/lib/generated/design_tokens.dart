// 由 tools/generate-design-tokens.mjs 從 shared/design/tokens.json 產生，不要手改。
// ignore_for_file: public_member_api_docs
import 'package:flutter/animation.dart' show Cubic;
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/painting.dart';

/// 顏色只用用途名稱取用。每個名稱的用途寫在 shared/design/tokens.json。
@immutable
class ApPalette {
  /// 頁面底色
  final Color bg;
  /// 卡片
  final Color surface;
  /// 次表面：輸入框底、選取前的底、表頭
  final Color surface2;
  /// 浮層：選單、對話框、浮動導覽
  final Color raised;
  /// 分隔線
  final Color line;
  /// 輸入框與按鈕的邊線
  final Color lineStrong;
  /// 主文字、支出、主數字
  final Color text;
  /// 次文字
  final Color text2;
  /// 弱文字，只放不讀也沒關係的內容
  final Color text3;
  /// 實心主按鈕的底
  final Color accent;
  /// 連結、選取中的文字與圖示
  final Color accentText;
  /// 主按鈕上的字
  final Color onAccent;
  /// 選取中的底
  final Color accentSoft;
  /// 收入
  final Color income;
  /// 收支圖裡的支出，清單的支出用 text
  final Color expenseChart;
  /// 股票上漲、賺
  final Color up;
  /// 上漲標籤的底
  final Color upSoft;
  /// 股票下跌、賠
  final Color down;
  /// 下跌標籤的底
  final Color downSoft;
  /// 要留意：快到上限、逾期、待處理
  final Color warn;
  /// 提醒的底
  final Color warnSoft;
  /// 刪除與無法復原
  final Color danger;
  /// 危險區塊的底
  final Color dangerSoft;
  /// 最後確認的刪除按鈕底，配白字
  final Color dangerSolid;
  /// 剛記好的那一列、剛變動的數字，亮一下就淡掉
  final Color fresh;
  /// 鍵盤焦點框
  final Color focus;
  /// 分類色 1
  final Color cat1;
  /// 分類色 2
  final Color cat2;
  /// 分類色 3
  final Color cat3;
  /// 分類色 4
  final Color cat4;
  /// 分類色 5
  final Color cat5;
  /// 分類色 6
  final Color cat6;
  /// 分類色 7
  final Color cat7;
  /// 分類色 8
  final Color cat8;
  /// 分類色 9
  final Color cat9;
  /// 分類色 10
  final Color cat10;
  /// 分類圖的「其他」
  final Color catOther;
  final Color pageTint;
  final Color planeLine;

  const ApPalette({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.raised,
    required this.line,
    required this.lineStrong,
    required this.text,
    required this.text2,
    required this.text3,
    required this.accent,
    required this.accentText,
    required this.onAccent,
    required this.accentSoft,
    required this.income,
    required this.expenseChart,
    required this.up,
    required this.upSoft,
    required this.down,
    required this.downSoft,
    required this.warn,
    required this.warnSoft,
    required this.danger,
    required this.dangerSoft,
    required this.dangerSolid,
    required this.fresh,
    required this.focus,
    required this.cat1,
    required this.cat2,
    required this.cat3,
    required this.cat4,
    required this.cat5,
    required this.cat6,
    required this.cat7,
    required this.cat8,
    required this.cat9,
    required this.cat10,
    required this.catOther,
    required this.pageTint,
    required this.planeLine,
  });

  static const light = ApPalette(
    bg: Color(0xFFF0F5F9),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFE8EFF5),
    raised: Color(0xFFFFFFFF),
    line: Color(0xFFDCE5ED),
    lineStrong: Color(0xFF71859A),
    text: Color(0xFF11263B),
    text2: Color(0xFF3D5469),
    text3: Color(0xFF54697D),
    accent: Color(0xFF6A3A92),
    accentText: Color(0xFF6A3A92),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFEFE9F7),
    income: Color(0xFF0A6690),
    expenseChart: Color(0xFFA8581C),
    up: Color(0xFFC3281E),
    upSoft: Color(0xFFFCEBE8),
    down: Color(0xFF12704A),
    downSoft: Color(0xFFE3F3EB),
    warn: Color(0xFF735400),
    warnSoft: Color(0xFFFBF0CF),
    danger: Color(0xFFA31C3A),
    dangerSoft: Color(0xFFFBE9EC),
    dangerSolid: Color(0xFFA31C3A),
    fresh: Color(0xFFDCECF8),
    focus: Color(0xFF6A3A92),
    cat1: Color(0xFFB86713),
    cat2: Color(0xFF279584),
    cat3: Color(0xFF8B3368),
    cat4: Color(0xFF6B7BD4),
    cat5: Color(0xFF5E5307),
    cat6: Color(0xFF794E9A),
    cat7: Color(0xFF718A43),
    cat8: Color(0xFF885036),
    cat9: Color(0xFF26567F),
    cat10: Color(0xFFAB73A7),
    catOther: Color(0xFF7E8FA0),
    pageTint: Color(0xFFDCECF8),
    planeLine: Color(0xFF0D2740),
  );

  static const dark = ApPalette(
    bg: Color(0xFF0B1322),
    surface: Color(0xFF141E30),
    surface2: Color(0xFF1C283C),
    raised: Color(0xFF233148),
    line: Color(0xFF27354B),
    lineStrong: Color(0xFF71819B),
    text: Color(0xFFEDF3FA),
    text2: Color(0xFFB9C7D9),
    text3: Color(0xFF94A5BC),
    accent: Color(0xFFD8B0EE),
    accentText: Color(0xFFDCB9F0),
    onAccent: Color(0xFF2A1238),
    accentSoft: Color(0xFF2D2645),
    income: Color(0xFF7CC6EE),
    expenseChart: Color(0xFFEDA873),
    up: Color(0xFFFF8379),
    upSoft: Color(0xFF3A2229),
    down: Color(0xFF7FDCAB),
    downSoft: Color(0xFF17332F),
    warn: Color(0xFFE9C964),
    warnSoft: Color(0xFF332E1E),
    danger: Color(0xFFFF9BAB),
    dangerSoft: Color(0xFF3A202C),
    dangerSolid: Color(0xFFB92F4D),
    fresh: Color(0xFF21395A),
    focus: Color(0xFFDCB9F0),
    cat1: Color(0xFFF0AB62),
    cat2: Color(0xFF46C7B2),
    cat3: Color(0xFFC9709F),
    cat4: Color(0xFF7AAEF4),
    cat5: Color(0xFFA4952C),
    cat6: Color(0xFFA98BE0),
    cat7: Color(0xFFB7CE9C),
    cat8: Color(0xFFD5805A),
    cat9: Color(0xFF5F97B8),
    cat10: Color(0xFFD6B6E4),
    catOther: Color(0xFF8494A9),
    pageTint: Color(0xFF14213B),
    planeLine: Color(0xFF0B1322),
  );

  /// 分類色 1～10，順序固定。
  List<Color> get categories => [cat1, cat2, cat3, cat4, cat5, cat6, cat7, cat8, cat9, cat10];

  static ApPalette lerp(ApPalette a, ApPalette b, double t) => ApPalette(
    bg: Color.lerp(a.bg, b.bg, t)!,
    surface: Color.lerp(a.surface, b.surface, t)!,
    surface2: Color.lerp(a.surface2, b.surface2, t)!,
    raised: Color.lerp(a.raised, b.raised, t)!,
    line: Color.lerp(a.line, b.line, t)!,
    lineStrong: Color.lerp(a.lineStrong, b.lineStrong, t)!,
    text: Color.lerp(a.text, b.text, t)!,
    text2: Color.lerp(a.text2, b.text2, t)!,
    text3: Color.lerp(a.text3, b.text3, t)!,
    accent: Color.lerp(a.accent, b.accent, t)!,
    accentText: Color.lerp(a.accentText, b.accentText, t)!,
    onAccent: Color.lerp(a.onAccent, b.onAccent, t)!,
    accentSoft: Color.lerp(a.accentSoft, b.accentSoft, t)!,
    income: Color.lerp(a.income, b.income, t)!,
    expenseChart: Color.lerp(a.expenseChart, b.expenseChart, t)!,
    up: Color.lerp(a.up, b.up, t)!,
    upSoft: Color.lerp(a.upSoft, b.upSoft, t)!,
    down: Color.lerp(a.down, b.down, t)!,
    downSoft: Color.lerp(a.downSoft, b.downSoft, t)!,
    warn: Color.lerp(a.warn, b.warn, t)!,
    warnSoft: Color.lerp(a.warnSoft, b.warnSoft, t)!,
    danger: Color.lerp(a.danger, b.danger, t)!,
    dangerSoft: Color.lerp(a.dangerSoft, b.dangerSoft, t)!,
    dangerSolid: Color.lerp(a.dangerSolid, b.dangerSolid, t)!,
    fresh: Color.lerp(a.fresh, b.fresh, t)!,
    focus: Color.lerp(a.focus, b.focus, t)!,
    cat1: Color.lerp(a.cat1, b.cat1, t)!,
    cat2: Color.lerp(a.cat2, b.cat2, t)!,
    cat3: Color.lerp(a.cat3, b.cat3, t)!,
    cat4: Color.lerp(a.cat4, b.cat4, t)!,
    cat5: Color.lerp(a.cat5, b.cat5, t)!,
    cat6: Color.lerp(a.cat6, b.cat6, t)!,
    cat7: Color.lerp(a.cat7, b.cat7, t)!,
    cat8: Color.lerp(a.cat8, b.cat8, t)!,
    cat9: Color.lerp(a.cat9, b.cat9, t)!,
    cat10: Color.lerp(a.cat10, b.cat10, t)!,
    catOther: Color.lerp(a.catOther, b.catOther, t)!,
    pageTint: Color.lerp(a.pageTint, b.pageTint, t)!,
    planeLine: Color.lerp(a.planeLine, b.planeLine, t)!,
  );
}

/// 首頁的天空。
@immutable
class ApSky {
  final List<Color> colors;
  final List<double> stops;
  final Color text;
  final Color text2;
  final Color route;
  final Color routeSoft;
  final Color ridgeFar;
  final Color ridgeNear;

  const ApSky._(
    this.colors,
    this.stops,
    this.text,
    this.text2,
    this.route,
    this.routeSoft,
    this.ridgeFar,
    this.ridgeNear,
  );

  static const dawn = ApSky._(
    [
      Color(0xFFF9C6D3),
      Color(0xFFFCD6CB),
      Color(0xFFFFE6CD),
      Color(0xFFFFF3DF),
    ],
    [0.0, 0.45, 0.78, 1.0],
    Color(0xFF3B1C33),
    Color(0xFF653F56),
    Color(0xFF3B1C33),
    Color(0xFF8B5F76),
    Color(0xFFF3D3D0),
    Color(0xFFF0DCD8),
  );

  static const day = ApSky._(
    [
      Color(0xFF9CCDF1),
      Color(0xFFBFE0F6),
      Color(0xFFDFEFFA),
      Color(0xFFFDF4E6),
    ],
    [0.0, 0.42, 0.76, 1.0],
    Color(0xFF0D2740),
    Color(0xFF2B4A67),
    Color(0xFF0D2740),
    Color(0xFF4A6C8C),
    Color(0xFFD3E2ED),
    Color(0xFFE2EBF2),
  );

  static const dusk = ApSky._(
    [
      Color(0xFFC3B3DC),
      Color(0xFFE9B3C4),
      Color(0xFFFFC3A8),
      Color(0xFFFFDCAE),
    ],
    [0.0, 0.42, 0.76, 1.0],
    Color(0xFF2F1739),
    Color(0xFF4F3154),
    Color(0xFF2F1739),
    Color(0xFF77506F),
    Color(0xFFE8B5AA),
    Color(0xFFE9C8BD),
  );

  static const night = ApSky._(
    [
      Color(0xFF090F2B),
      Color(0xFF13204A),
      Color(0xFF1E3460),
      Color(0xFF2A4567),
    ],
    [0.0, 0.42, 0.76, 1.0],
    Color(0xFFF4F8FF),
    Color(0xFFC8D6EC),
    Color(0xFFF4F8FF),
    Color(0xFF93ABD0),
    Color(0xFF24395A),
    Color(0xFF16233A),
  );

  static const planeWing = Color(0xFFFFCF5C);
  static const planeBody = Color(0xFFFFFAF0);

  /// 每種天空從幾點開始。[hour] 是帳本時區的時間，可以有小數。
  static ApSky at(double hour) => switch (hour) {
    >= 18.5 => night,
    >= 16.5 => dusk,
    >= 8.0 => day,
    >= 5.0 => dawn,
    _ => night,
  };
}

/// 字級。行高是倍數，數字一律等寬。
abstract final class ApType {
  static const hero = TextStyle(
    fontSize: 72.0,
    height: 76 / 72,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const heroMobile = TextStyle(
    fontSize: 52.0,
    height: 56 / 52,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const amountLarge = TextStyle(
    fontSize: 34.0,
    height: 40 / 34,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const amountMid = TextStyle(
    fontSize: 26.0,
    height: 32 / 26,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const title = TextStyle(
    fontSize: 24.0,
    height: 32 / 24,
    fontWeight: FontWeight.w700,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const section = TextStyle(
    fontSize: 17.0,
    height: 24 / 17,
    fontWeight: FontWeight.w700,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const row = TextStyle(
    fontSize: 16.0,
    height: 24 / 16,
    fontWeight: FontWeight.w500,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const amountRow = TextStyle(
    fontSize: 17.0,
    height: 24 / 17,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const body = TextStyle(
    fontSize: 15.0,
    height: 22 / 15,
    fontWeight: FontWeight.w400,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const sub = TextStyle(
    fontSize: 13.0,
    height: 18 / 13,
    fontWeight: FontWeight.w400,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const tiny = TextStyle(
    fontSize: 12.0,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

abstract final class ApCorner {
  static const double tag = 8.0;
  static const double control = 12.0;
  static const double card = 18.0;
  static const double sheet = 24.0;
  static const double pill = 999.0;
}

abstract final class ApTime {
  static const press = Duration(milliseconds: 100);
  static const toggle = Duration(milliseconds: 150);
  static const expand = Duration(milliseconds: 200);
  static const dialog = Duration(milliseconds: 220);
  static const sheet = Duration(milliseconds: 280);
  static const exit = Duration(milliseconds: 150);
  static const chart = Duration(milliseconds: 300);
  static const mark = Duration(milliseconds: 1600);
  static const ease = Cubic(0.22, 1.0, 0.36, 1.0);
}

abstract final class ApLayout {
  static const double sidebar = 240.0;
  static const double rail = 80.0;
  static const double topbar = 64.0;
  static const double content = 1200.0;
  static const double form = 720.0;
  static const double wide = 1560.0;
  static const double panel = 420.0;
  static const double tablet = 600.0;
  static const double desktop = 1200.0;
  static const double touch = 48.0;
  static const double rowPhone = 64.0;
  static const double rowDesktop = 52.0;
}

abstract final class ApShadow {
  static const card = [
    BoxShadow(
      color: Color(0x0A11263B),
      offset: Offset(0.0, 1.0),
      blurRadius: 2.0,
    ),
    BoxShadow(
      color: Color(0x0D11263B),
      offset: Offset(0.0, 6.0),
      blurRadius: 20.0,
    ),
  ];
  static const float = [
    BoxShadow(
      color: Color(0x1411263B),
      offset: Offset(0.0, 2.0),
      blurRadius: 6.0,
    ),
    BoxShadow(
      color: Color(0x2411263B),
      offset: Offset(0.0, 12.0),
      blurRadius: 32.0,
    ),
  ];
  static const floatDark = [
    BoxShadow(
      color: Color(0x66000000),
      offset: Offset(0.0, 12.0),
      blurRadius: 32.0,
    ),
  ];
}
