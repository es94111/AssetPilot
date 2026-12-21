import 'package:material_ui/material_ui.dart';

import '../brand.dart';
import '../l10n.dart';
import '../theme.dart';

class SplashScreen extends StatefulWidget {
  final VoidCallback onDone;

  const SplashScreen({super.key, required this.onDone});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: ApMotion.slow)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) widget.onDone();
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (apReduceMotion(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_controller.isCompleted) _controller.value = 1;
      });
    } else if (_controller.isDismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: BrandBackdrop(
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(ApSpace.lg),
              child: FadeTransition(
                opacity: Tween(begin: .8, end: 1.0).animate(_controller),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const AssetPilotMark(),
                    const SizedBox(height: ApSpace.lg),
                    Text(
                      'AssetPilot',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.displaySmall,
                    ),
                    const SizedBox(height: ApSpace.xs),
                    Text(
                      trKey('publicHomeTagline'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
