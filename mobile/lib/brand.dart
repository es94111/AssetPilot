import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// App glyphs exported from the matching Web components.
enum ApIconName {
  /// 三片金色羽翼，連藍天的圓角底一起，和網頁的 `public/logo.svg` 是同一張。
  logo,
  pilot,
  home,
  wallet,
  stocks,
  more,
  sparkle,
  shield,
  net,
  income,
  expense,
  bank,
  report,
  ledger,
  category,
  recurring,
  budget,
  settings,
  record,
  calendar,
  empty,
  google;

  String get assetPath {
    final folder = switch (this) {
      logo || pilot || empty || google => 'brand',
      _ => 'icons',
    };
    return 'assets/$folder/$name.svg';
  }
}

class ApIcon extends StatelessWidget {
  const ApIcon(this.icon, {super.key, this.size, this.color});

  final ApIconName icon;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final icons = IconTheme.of(context);
    final side = size ?? icons.size ?? 24;
    final ink = color ?? icons.color ?? Theme.of(context).colorScheme.onSurface;
    return SvgPicture.asset(
      icon.assetPath,
      width: side,
      height: side,
      theme: SvgTheme(currentColor: ink),
      excludeFromSemantics: true,
    );
  }
}

class AssetPilotMark extends StatelessWidget {
  const AssetPilotMark({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 64,
      height: 64,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: ApRadius.rLg,
      ),
      child: const ApIcon(ApIconName.pilot, size: 44),
    );
  }
}

class BrandBackdrop extends StatelessWidget {
  const BrandBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: child,
    );
  }
}
