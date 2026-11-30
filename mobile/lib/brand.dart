import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'theme.dart';

/// App glyphs exported from the matching Web components.
enum ApIconName {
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
  google,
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
      'assets/brand/${icon.name}.svg',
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
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 80,
          height: 80,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            border: Border.all(color: scheme.primary.withValues(alpha: .30)),
            borderRadius: ApRadius.rXl,
          ),
          child: const ApIcon(ApIconName.pilot, size: 60),
        ),
        PositionedDirectional(
          top: -4,
          end: -4,
          child: Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.surface,
              shape: BoxShape.circle,
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: ApIcon(ApIconName.sparkle, size: 14, color: scheme.primary),
          ),
        ),
      ],
    );
  }
}

class BrandBackdrop extends StatelessWidget {
  const BrandBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = apTokens(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: tokens.pageGradient,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          PositionedDirectional(
            top: -76,
            start: -90,
            child: _Glow(color: scheme.primary, size: 300),
          ),
          PositionedDirectional(
            bottom: -100,
            end: -105,
            child: _Glow(color: tokens.net, size: 330),
          ),
          child,
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            colors: [color.withValues(alpha: .13), color.withValues(alpha: 0)],
          ),
        ),
      ),
    );
  }
}
