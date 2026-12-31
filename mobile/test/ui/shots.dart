// 把畫面畫成圖的工具。平常只檢查不溢出；設了環境變數 AP_SHOTS=<資料夾> 才會存圖：
//   AP_SHOTS=/tmp/shots flutter test test/ui/gallery_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:assetpilot/l10n.dart';
import 'package:assetpilot/theme.dart';

bool _fontsLoaded = false;

/// 載入 App 實際打包的字型，包含圖示。
Future<void> loadAppFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family['family'] as String);
    for (final font in family['fonts'] as List) {
      loader.addFont(rootBundle.load((font as Map)['asset'] as String));
    }
    await loader.load();
  }
}

class Device {
  const Device(this.name, this.platform, this.size, this.top, this.bottom);

  final String name;
  final TargetPlatform platform;
  final Size size;
  final double top;
  final double bottom;

  static const iphone = Device(
    'ios',
    TargetPlatform.iOS,
    Size(393, 852),
    59,
    34,
  );
  static const android = Device(
    'and',
    TargetPlatform.android,
    Size(412, 915),
    40,
    24,
  );
  static const narrow = Device(
    'w360',
    TargetPlatform.android,
    Size(360, 740),
    32,
    24,
  );
  static const large = Device(
    'w430',
    TargetPlatform.iOS,
    Size(430, 932),
    59,
    34,
  );
  static const se = Device('se', TargetPlatform.iOS, Size(375, 667), 20, 0);
  static const tablet = Device(
    'pad',
    TargetPlatform.iOS,
    Size(834, 1112),
    24,
    20,
  );
}

final _boundary = GlobalKey();

/// 在 [device] 上打開 [home]，做完 [act] 之後畫成一張圖。
Future<void> shoot(
  WidgetTester tester,
  String name,
  Device device,
  Widget home, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
  Future<void> Function()? act,
}) async {
  await tester.runAsync(loadAppFonts);
  debugDefaultTargetPlatformOverride = device.platform;
  debugDisableShadows = false;
  tester.view
    ..devicePixelRatio = 2
    ..physicalSize = device.size * 2
    ..padding = FakeViewPadding(top: device.top * 2, bottom: device.bottom * 2)
    ..viewPadding = FakeViewPadding(
      top: device.top * 2,
      bottom: device.bottom * 2,
    );
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  try {
    await tester.pumpWidget(
      RepaintBoundary(
        key: _boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildAssetPilotTheme(brightness),
          locale: appLocale,
          supportedLocales: [appLocale],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          home: home,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    if (act != null) await act();
    // 先推一格讓動畫開始，再推到播完，截到的才是最後的樣子。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull, reason: '$name ${device.name}');
    final folder = Platform.environment['AP_SHOTS'] ?? '';
    if (folder.isEmpty) return;
    final file = [
      name,
      device.name,
      if (brightness == Brightness.dark) 'dark',
      if (textScale != 1) '${(textScale * 100).round()}',
    ].join('-');
    await tester.runAsync(() async {
      final render =
          _boundary.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await render.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$folder/$file.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
    });
  } finally {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    debugDefaultTargetPlatformOverride = null;
    debugDisableShadows = true;
  }
}
