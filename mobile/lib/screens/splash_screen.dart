import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../theme.dart' show ApMotion, apReduceMotion;
import '../ui/charts/charts.dart';
import '../ui/ui.dart';
import 'entry/entry_sky.dart';

/// 打開 App 的第一個畫面，和登入頁同一片天空。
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
  Widget build(BuildContext context) => EntryPage(
    child: FadeTransition(
      opacity: Tween(begin: .8, end: 1.0).animate(_controller),
      child: Builder(
        builder: (context) {
          final sky = ApSkyScope.of(context);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const EntryMark(),
              const SizedBox(height: 16),
              Text(
                'AssetPilot',
                textAlign: TextAlign.center,
                style: ApType.title.copyWith(color: sky.text),
              ),
              const SizedBox(height: 4),
              Text(
                trKey('publicHomeTagline'),
                textAlign: TextAlign.center,
                style: ApType.row.copyWith(color: sky.text2),
              ),
            ],
          );
        },
      ),
    ),
  );
}
