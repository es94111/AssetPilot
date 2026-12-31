import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import '../../ui/charts/charts.dart';
import '../../ui/charts/plane.dart';
import '../../ui/charts/sky_painter.dart';
import '../../ui/ui.dart';

/// 一段示範排好的結果：每個東西在哪裡、什麼時候動。
///
/// 由 `tools/generate-app-content.mjs` 從 `shared/guide/scenes.json` 產生，和網頁用同一份
/// `lib/guide/stage.ts` 排版與排時間，所以兩邊的位置與快慢一定相同。這裡只負責畫。
class GuideTimeline {
  GuideTimeline._(
    this.height,
    this._paper,
    this.total,
    this.steps,
    this._parts,
    this._flight,
  );

  factory GuideTimeline.fromJson(Map<String, dynamic> json) => GuideTimeline._(
    (json['height'] as num).toDouble(),
    Rect.fromLTWH(
      16,
      (json['paper']['y'] as num).toDouble(),
      288,
      (json['paper']['h'] as num).toDouble(),
    ),
    (json['total'] as num).toDouble(),
    [
      for (final step in json['steps'] as List)
        (
          start: (step['start'] as num).toDouble(),
          still: (step['still'] as num).toDouble(),
        ),
    ],
    [for (final part in json['parts'] as List) _Part.fromJson(part as Map)],
    _Flight(json['flight'] as Map),
  );

  static final _cache = <String, GuideTimeline>{};

  /// 每一課一個檔案，打開那一課才讀。
  static Future<GuideTimeline> load(String lesson) async =>
      _cache[lesson] ??= GuideTimeline.fromJson(
        jsonDecode(await rootBundle.loadString('assets/guide/$lesson.json'))
            as Map<String, dynamic>,
      );

  /// 寬固定 320。課程高 240，首頁的引導卡高 124。
  final double height;
  final Rect _paper;

  /// 全長，毫秒。
  final double total;

  /// 每一步從哪裡開始，以及不播動畫時停在哪一刻。
  final List<({double start, double still})> steps;
  final List<_Part> _parts;
  final _Flight _flight;
}

/// `[毫秒, 值…]` 依序排開。兩點之間用 tokens.json 的 ease，飛行用直線。
class _Track {
  _Track(List<dynamic> raw, this.size)
    : _raw = [for (final n in raw) (n as num).toDouble()];

  static _Track? of(Object? raw, int size) =>
      raw == null ? null : _Track(raw as List, size);

  final List<double> _raw;

  /// 一格有幾個數字，包含時間。
  final int size;

  double at(double t, int channel, {Curve curve = ApTime.ease}) {
    final last = _raw.length - size;
    if (t <= _raw[0]) return _raw[channel];
    if (t >= _raw[last]) return _raw[last + channel];
    // 二分搜尋：一段最多一百多格，每一幀都要查。
    var low = 0, high = _raw.length ~/ size - 1;
    while (high - low > 1) {
      final middle = (low + high) >> 1;
      if (_raw[middle * size] <= t) {
        low = middle;
      } else {
        high = middle;
      }
    }
    final from = low * size, to = high * size;
    final a = _raw[from + channel], b = _raw[to + channel];
    if (a == b) return a;
    final share = (t - _raw[from]) / (_raw[to] - _raw[from]);
    return a + (b - a) * curve.transform(share.clamp(0, 1));
  }
}

class _Part {
  _Part._(this.kind, Map<dynamic, dynamic> json)
    : o = _Track.of(json['o'], 2),
      m = _Track.of(json['m'], 3),
      s = _Track.of(json['s'], 3),
      p = _Track.of(json['p'], 2),
      at = json['at'] == null
          ? Offset.zero
          : Offset(
              (json['at'][0] as num).toDouble(),
              (json['at'][1] as num).toDouble(),
            ),
      parts = [
        for (final part in json['parts'] as List? ?? const [])
          _Part.fromJson(part as Map),
      ],
      _n = {
        for (final key in const ['x', 'y', 'w', 'h', 'r', 'size', 'width'])
          if (json[key] != null) key: (json[key] as num).toDouble(),
      },
      bold = json['bold'] as int? ?? 400,
      text = (json['t'] ?? json['name'] ?? '') as String,
      tone = (json['tone'] ?? json['fill']) as String?,
      line = json['line'] as String?,
      end = json['end'] as String?,
      max = (json['max'] as num?)?.toDouble(),
      dots = json['dots'] == true,
      points = _points(json['pts'] as List?);

  factory _Part.fromJson(Map<dynamic, dynamic> json) =>
      _Part._(json['k'] as String, json);

  final String kind;
  final _Track? o, m, s, p;
  final Offset at;
  final List<_Part> parts;
  final Map<String, double> _n;
  final int bold;
  final String text;
  final String? tone, line, end;

  /// 執行時才填的字最寬到這裡，放不下就截斷。
  final double? max;
  final bool dots;
  final Path? points;

  double operator [](String key) => _n[key] ?? 0;
  Rect get rect => Rect.fromLTWH(this['x'], this['y'], this['w'], this['h']);
}

Path? _points(List<dynamic>? raw) {
  if (raw == null) return null;
  final path = Path()
    ..moveTo((raw[0] as num).toDouble(), (raw[1] as num).toDouble());
  for (var i = 2; i < raw.length; i += 2) {
    path.lineTo((raw[i] as num).toDouble(), (raw[i + 1] as num).toDouble());
  }
  return path;
}

typedef _Stop = ({
  Offset at,
  String? number,
  String? label,
  _Track ahead,
  _Track past,
});

class _Flight {
  _Flight(Map<dynamic, dynamic> json)
    : at = _Track(json['at'] as List, 4),
      route = _points(json['pts'] as List)!,
      trails = [
        for (final trail in json['trails'] as List)
          (
            path: _points(trail['pts'] as List)!,
            p: _Track(trail['p'] as List, 2),
          ),
      ],
      mail = _Track.of(json['mail'], 2),
      stops = [
        for (final stop in json['stops'] as List)
          (
            at: Offset(
              (stop['x'] as num).toDouble(),
              (stop['y'] as num).toDouble(),
            ),
            number: stop['n'] as String?,
            label: stop['label'] as String?,
            ahead: _Track(stop['ahead'] as List, 2),
            past: _Track(stop['past'] as List, 2),
          ),
      ];

  final _Track at;
  final _Track? mail;
  final Path route;
  final List<({Path path, _Track p})> trails;
  final List<_Stop> stops;
}

/// 示範用到的圖示。名稱要直接寫在這裡，打包時才會只留下用到的字形。
const guideIcons = <String, IconData>{
  'arrow-left-right': ApIcons.arrowLeftRight,
  'banknote': ApIcons.banknote,
  'bell': ApIcons.bell,
  'book-open': ApIcons.bookOpen,
  'building-2': ApIcons.building2,
  'calendar-days': ApIcons.calendarDays,
  'camera': ApIcons.camera,
  'chart-line': ApIcons.chartLine,
  'chart-pie': ApIcons.chartPie,
  'check': ApIcons.check,
  'chevron-down': ApIcons.chevronDown,
  'chevron-left': ApIcons.chevronLeft,
  'chevron-right': ApIcons.chevronRight,
  'circle-check': ApIcons.circleCheck,
  'circle-x': ApIcons.circleX,
  'clock': ApIcons.clock,
  'coffee': ApIcons.coffee,
  'cooking-pot': ApIcons.cookingPot,
  'copy': ApIcons.copy,
  'credit-card': ApIcons.creditCard,
  'database': ApIcons.database,
  'download': ApIcons.download,
  'ellipsis': ApIcons.ellipsis,
  'eye': ApIcons.eye,
  'eye-off': ApIcons.eyeOff,
  'file-archive': ApIcons.fileArchive,
  'file-spreadsheet': ApIcons.fileSpreadsheet,
  'file-text': ApIcons.fileText,
  'fingerprint': ApIcons.fingerprint,
  'flag': ApIcons.flag,
  'gift': ApIcons.gift,
  'globe': ApIcons.globe,
  'history': ApIcons.history,
  'hourglass': ApIcons.hourglass,
  'house': ApIcons.house,
  'house-plus': ApIcons.housePlus,
  'image': ApIcons.image,
  'key-round': ApIcons.keyRound,
  'landmark': ApIcons.landmark,
  'link': ApIcons.link,
  'list-checks': ApIcons.listChecks,
  'lock': ApIcons.lock,
  'log-out': ApIcons.logOut,
  'mail': ApIcons.mail,
  'mail-check': ApIcons.mailCheck,
  'map-pin': ApIcons.mapPin,
  'message-circle': ApIcons.messageCircle,
  'monitor': ApIcons.monitor,
  'package': ApIcons.package,
  'pencil': ApIcons.pencil,
  'phone': ApIcons.phone,
  'piggy-bank': ApIcons.piggyBank,
  'plane': ApIcons.plane,
  'plus': ApIcons.plus,
  'receipt-text': ApIcons.receiptText,
  'refresh-cw': ApIcons.refreshCw,
  'search': ApIcons.search,
  'send': ApIcons.send,
  'server': ApIcons.server,
  'settings': ApIcons.settings,
  'shield-check': ApIcons.shieldCheck,
  'shopping-basket': ApIcons.shoppingBasket,
  'sliders-horizontal': ApIcons.slidersHorizontal,
  'smartphone': ApIcons.smartphone,
  'soup': ApIcons.soup,
  'sparkles': ApIcons.sparkles,
  'star': ApIcons.star,
  'store': ApIcons.store,
  'tag': ApIcons.tag,
  'train-front': ApIcons.trainFront,
  'triangle-alert': ApIcons.triangleAlert,
  'upload': ApIcons.upload,
  'user': ApIcons.user,
  'user-plus': ApIcons.userPlus,
  'users': ApIcons.users,
  'utensils': ApIcons.utensils,
  'wallet': ApIcons.wallet,
  'wifi': ApIcons.wifi,
  'wifi-off': ApIcons.wifiOff,
  'workflow': ApIcons.workflow,
  'zap': ApIcons.zap,
};

/// 舞台：畫出 [time]（毫秒）那一刻的樣子。[time] 是動畫時只重畫，不會重排版。
///
/// 對報讀軟體隱藏，同樣的內容寫在旁邊的步驟文字裡。
class GuideStage extends StatefulWidget {
  const GuideStage({
    super.key,
    required this.timeline,
    required this.time,
    this.values = const {},
    this.corner = ApCorner.card,
    this.hour,
  });

  final GuideTimeline timeline;
  final Animation<double> time;

  /// 引導卡裡 `{名稱}` 要填的字，例如 `{'was': '−120', 'now': '19,880'}`。金額由頁面
  /// 排好，才會跟著「隱藏金額」。
  final Map<String, String> values;

  /// 圓角，見 `GuideCardArt`。
  final double corner;

  /// 天空的時段。沒給就用手機現在的時間。
  final double? hour;

  @override
  State<GuideStage> createState() => _GuideStageState();
}

class _GuideStageState extends State<GuideStage> {
  final _words = _Words();

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final GuideStage(:timeline, :time, :values, :corner, :hour) = widget;
    final now = DateTime.now();
    final sky = apSkyFor(
      hour ?? now.hour + now.minute / 60,
      Theme.of(context).brightness,
    );
    final palette = context.ap;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(corner),
        child: AspectRatio(
          aspectRatio: 320 / timeline.height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  painter: _BackdropPainter(
                    sky,
                    palette,
                    timeline._paper,
                    ground: corner == 0 ? palette.surface : palette.bg,
                  ),
                ),
              ),
              RepaintBoundary(
                child: CustomPaint(
                  painter: _StagePainter(
                    timeline: timeline,
                    time: time,
                    palette: palette,
                    sky: sky,
                    font: DefaultTextStyle.of(context).style,
                    values: values,
                    words: _words,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 排好的字，同一段示範裡重複使用。顏色不含透明度：淡入淡出改用圖層，否則每一格都是
/// 新的顏色，要重排一次。
class _Words {
  final _done = <String, TextPainter>{};

  TextPainter of(
    String text,
    TextStyle style, [
    double max = double.infinity,
  ]) => _done.putIfAbsent(
    '$text|$max|${style.fontFamily}|${style.fontSize}|${style.fontWeight}|${style.color!.toARGB32()}',
    () => TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: max.isFinite ? '…' : null,
    )..layout(maxWidth: max),
  );

  void dispose() {
    for (final word in _done.values) {
      word.dispose();
    }
    _done.clear();
  }
}

/// 不會動的部分：天空與白紙，只畫一次。
class _BackdropPainter extends CustomPainter {
  const _BackdropPainter(
    this.sky,
    this.palette,
    this.paper, {
    required this.ground,
  });

  final ApSky sky;
  final ApPalette palette;
  final Rect paper;

  /// 最前面那座山的顏色。
  final Color ground;

  @override
  void paint(Canvas canvas, Size size) {
    ApSkyPainter(
      sky: sky,
      ground: ground,
      clouds: const [(x: .82, y: .2, reach: 52)],
    ).paint(canvas, size);
    canvas.scale(size.width / 320);
    final sheet = RRect.fromRectAndRadius(paper, const Radius.circular(16));
    for (final shadow in ApShadow.float) {
      canvas.drawRRect(
        sheet.shift(shadow.offset / 2),
        shadow.toPaint()
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            shadow.blurSigma / 2,
          ),
      );
    }
    canvas.drawRRect(sheet, Paint()..color = palette.surface);
    if (apSkyIsDark(sky)) {
      canvas.drawRRect(
        sheet,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = palette.line,
      );
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) =>
      old.sky != sky ||
      old.palette != palette ||
      old.paper != paper ||
      old.ground != ground;
}

class _StagePainter extends CustomPainter {
  _StagePainter({
    required this.timeline,
    required this.time,
    required this.palette,
    required this.sky,
    required this.font,
    required this.values,
    required this.words,
  }) : super(repaint: time);

  final GuideTimeline timeline;
  final Animation<double> time;
  final ApPalette palette;
  final ApSky sky;
  final TextStyle font;
  final Map<String, String> values;
  final _Words words;

  static final _slot = RegExp(r'^\{(\w+)\}$');
  String _fill(String text) => switch (_slot.firstMatch(text)?.group(1)) {
    final name? => values[name] ?? '',
    _ => text,
  };

  late final _colors = <String, Color>{
    'surface': palette.surface,
    'surface2': palette.surface2,
    'raised': palette.raised,
    'line': palette.line,
    'lineStrong': palette.lineStrong,
    'text': palette.text,
    'text2': palette.text2,
    'text3': palette.text3,
    'accent': palette.accent,
    'accentText': palette.accentText,
    'accentSoft': palette.accentSoft,
    'onAccent': palette.onAccent,
    'income': palette.income,
    'expenseChart': palette.expenseChart,
    'up': palette.up,
    'down': palette.down,
    'warn': palette.warn,
    'warnSoft': palette.warnSoft,
    'danger': palette.danger,
    'dangerSoft': palette.dangerSoft,
    'catOther': palette.catOther,
    for (final (i, color) in palette.categories.indexed) 'cat${i + 1}': color,
  };

  /// `cat1/14` 是 14% 的顏色疊在卡片上，和網頁的 color-mix 相同。
  Color _color(String tone) {
    final [name, ...share] = tone.split('/');
    final base = _colors[name]!;
    return share.isEmpty
        ? base
        : name == 'accent'
        ? base.withValues(alpha: int.parse(share.first) / 100)
        : Color.lerp(palette.surface, base, int.parse(share.first) / 100)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    canvas.scale(size.width / 320);
    _fly(canvas, t);
    for (final part in timeline._parts) {
      _draw(canvas, part, t);
    }
  }

  /// 從透明到不透明的那段時間，整個畫在一個圖層上再淡化，和網頁 SVG 的 opacity 相同：
  /// 疊在一起的字和底不會透出來。同時在淡的最多五個。
  void _layer(Canvas canvas, double opacity) =>
      canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, opacity));

  void _draw(Canvas canvas, _Part part, double t) {
    final opacity = part.o?.at(t, 1) ?? 1;
    if (opacity <= .002) return;
    final fades = opacity < 1, moves = part.m != null || part.s != null;
    if (fades) {
      _layer(canvas, opacity);
    } else if (moves) {
      canvas.save();
    }
    if (moves) {
      if (part.m case final m?) canvas.translate(m.at(t, 1), m.at(t, 2));
      if (part.s case final s?) {
        canvas
          ..translate(part.at.dx, part.at.dy)
          ..scale(s.at(t, 1), s.at(t, 2))
          ..translate(-part.at.dx, -part.at.dy);
      }
    }
    switch (part.kind) {
      case 'g':
        for (final child in part.parts) {
          _draw(canvas, child, t);
        }
      case 'box':
        final box = RRect.fromRectAndRadius(
          part.rect,
          Radius.circular(part['r']),
        );
        if (part.tone case final tone?) {
          canvas.drawRRect(box, Paint()..color = _color(tone));
        }
        if (part.line case final line?) {
          canvas.drawRRect(
            box,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1
              ..color = _color(line),
          );
        }
      case 'text':
        _write(canvas, part, _color(part.tone!));
      case 'icon':
        final icon = guideIcons[part.text]!;
        final glyph = words.of(
          String.fromCharCode(icon.codePoint),
          TextStyle(
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontSize: part['size'],
            height: 1,
            color: _color(part.tone!),
          ),
        );
        glyph.paint(canvas, Offset(part['x'], part['y']));
      case 'path':
        _trace(
          canvas,
          part.points!,
          part.p?.at(t, 1) ?? 1,
          part.dots,
          part['width'],
          _color(part.tone!),
        );
    }
    if (fades || moves) canvas.restore();
  }

  void _write(Canvas canvas, _Part part, Color color) {
    final word = words.of(
      _fill(part.text),
      font.copyWith(
        fontSize: part['size'],
        fontWeight: FontWeight.values[part.bold ~/ 100 - 1],
        color: color,
        height: 1,
        letterSpacing: 0,
        wordSpacing: 0,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      part.max ?? double.infinity,
    );
    final x = switch (part.end) {
      'middle' => part['x'] - word.width / 2,
      'end' => part['x'] - word.width,
      _ => part['x'],
    };
    final base = word.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    word.paint(canvas, Offset(x, part['y'] - base));
  }

  /// 線畫到 [share]。點線是還沒走的路。
  void _trace(
    Canvas canvas,
    Path path,
    double share,
    bool dots,
    double width,
    Color color,
  ) {
    final metric = path.computeMetrics().first;
    if (dots) {
      final dot = Paint()..color = color;
      for (var d = 0.0; d < metric.length; d += 5.6) {
        final at = metric.getTangentForOffset(d);
        if (at != null) canvas.drawCircle(at.position, width / 2, dot);
      }
      return;
    }
    if (share <= 0) return;
    canvas.drawPath(
      metric.extractPath(0, metric.length * share),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = width
        ..color = color,
    );
  }

  void _fly(Canvas canvas, double t) {
    final flight = timeline._flight;
    _trace(canvas, flight.route, 1, true, 1.8, sky.route);
    for (final trail in flight.trails) {
      _trace(
        canvas,
        trail.path,
        trail.p.at(t, 1, curve: Curves.linear),
        false,
        1.8,
        sky.route,
      );
    }
    for (final stop in flight.stops) {
      _stop(canvas, stop, stop.ahead.at(t, 1), past: false);
      _stop(canvas, stop, stop.past.at(t, 1), past: true);
      if (stop.label case final label?) {
        _center(
          canvas,
          _fill(label),
          12,
          FontWeight.w600,
          sky.text,
          stop.at + const Offset(0, 19),
        );
      }
    }
    final x = flight.at.at(t, 1, curve: Curves.linear);
    final y = flight.at.at(t, 2, curve: Curves.linear);
    final turn = flight.at.at(t, 3, curve: Curves.linear) * math.pi / 180;
    final edge = apSkyPalette(sky).planeLine;
    final mail = flight.mail?.at(t, 1) ?? 0;
    if (mail > .002) {
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(turn);
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.2
        ..color = _fade(edge, mail);
      final letter = RRect.fromRectAndRadius(
        const Rect.fromLTWH(-40, 3, 17, 12),
        const Radius.circular(2.5),
      );
      canvas
        ..drawPath(
          Path()
            ..moveTo(-15, 1)
            ..cubicTo(-20, 5, -22, 7, -24, 8),
          line,
        )
        ..drawRRect(letter, Paint()..color = _fade(ApSky.planeBody, mail))
        ..drawRRect(letter, line)
        ..drawPath(
          Path()
            ..moveTo(-39, 5)
            ..lineTo(-31.5, 10)
            ..lineTo(-24, 5),
          line,
        )
        ..restore();
    }
    paintPlane(canvas, Offset(x, y), turn, 28.8, edge);
  }

  /// 停靠點。課程寫號碼，起步清單走過後打勾。
  void _stop(Canvas canvas, _Stop stop, double seen, {required bool past}) {
    if (seen <= .002) return;
    if (seen < 1) _layer(canvas, seen);
    final ink = past ? palette.surface : palette.text;
    canvas
      ..drawCircle(
        stop.at,
        8.5,
        Paint()..color = past ? palette.text : palette.surface,
      )
      ..drawCircle(
        stop.at,
        8.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = past ? palette.surface : sky.route,
      );
    if (stop.number case final number?) {
      _center(
        canvas,
        number,
        11,
        FontWeight.w700,
        ink,
        stop.at + const Offset(0, 4),
      );
    } else if (past) {
      canvas.drawPath(
        Path()
          ..moveTo(stop.at.dx - 3.6, stop.at.dy + .3)
          ..relativeLineTo(2.6, 2.6)
          ..relativeLineTo(4.8, -5.4),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 1.8
          ..color = ink,
      );
    }
    if (seen < 1) canvas.restore();
  }

  /// [at] 是字的中間與基線。
  void _center(
    Canvas canvas,
    String text,
    double size,
    FontWeight weight,
    Color color,
    Offset at,
  ) {
    final word = words.of(
      text,
      font.copyWith(
        fontSize: size,
        fontWeight: weight,
        height: 1,
        letterSpacing: 0,
        wordSpacing: 0,
        color: color,
      ),
    );
    final base = word.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    word.paint(canvas, Offset(at.dx - word.width / 2, at.dy - base));
  }

  Color _fade(Color color, double opacity) =>
      color.withValues(alpha: color.a * opacity);

  @override
  bool shouldRepaint(_StagePainter old) =>
      old.timeline != timeline ||
      old.time != time ||
      old.palette != palette ||
      old.sky != sky ||
      old.font != font ||
      old.values != values;
}
