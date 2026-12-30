import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// Uses the platform route transitions, with a stationary presentation when
/// the operating system requests reduced motion.
class ApPageTransitionsTheme extends PageTransitionsTheme {
  const ApPageTransitionsTheme();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (!MediaQuery.disableAnimationsOf(context)) {
      return super.buildTransitions(
        route,
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }

    final platform = Theme.of(context).platform;
    if (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS) {
      // The Cupertino builder also handles the edge-swipe gesture. Keep it
      // and hold the visual transition at rest instead of removing the builder.
      return const CupertinoPageTransitionsBuilder().buildTransitions(
        route,
        context,
        kAlwaysCompleteAnimation,
        kAlwaysDismissedAnimation,
        child,
      );
    }
    return child;
  }

  @override
  DelegatedTransitionBuilder? delegatedTransition(TargetPlatform platform) {
    final delegate = super.delegatedTransition(platform);
    if (delegate == null) return null;
    return (context, animation, secondaryAnimation, allowSnapshotting, child) =>
        MediaQuery.disableAnimationsOf(context)
        ? child
        : delegate(
            context,
            animation,
            secondaryAnimation,
            allowSnapshotting,
            child,
          );
  }
}
