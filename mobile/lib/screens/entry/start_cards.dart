import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'guide_scene.dart';

typedef GuideLesson = ({GuideExample example, String title, String body});

List<GuideLesson> startCards() => [
  (
    example: GuideExample.lunch,
    title: trKey('uiAppStartAddTitle'),
    body: trKey('uiAppStartAddBody'),
  ),
  (
    example: GuideExample.budget,
    title: trKey('uiAppStartHomeTitle'),
    body: trKey('uiAppStartHomeBody'),
  ),
  (
    example: GuideExample.report,
    title: trKey('uiAppStartMoreTitle'),
    body: trKey('uiAppStartMoreBody'),
  ),
];

bool guideReduceMotion(BuildContext context) {
  final disableAnimations = MediaQuery.disableAnimationsOf(context);
  // Flutter 的 MediaQuery 對應 Android，iOS 則提供自己的減少動態開關。
  return disableAnimations ||
      View.of(context).platformDispatcher.accessibilityFeatures.reduceMotion;
}

/// 三段入門教學在窄螢幕和大字級時會優先呈現文字。
class StartCard extends StatelessWidget {
  const StartCard({super.key, required this.lesson, this.active = true});

  final GuideLesson lesson;
  final bool active;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    excluding: !active,
    child: LayoutBuilder(
      builder: (context, box) {
        final showScene =
            box.maxHeight >= 300 &&
            MediaQuery.textScalerOf(context).scale(16) < 24;
        return SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 436),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: GuideDemo(
                    example: lesson.example,
                    active: active,
                    showScene: showScene,
                    showHeading: true,
                    sceneLabel: lesson.title,
                    explanation: lesson.body,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// 動畫僅更新示範區，在教學目錄詳細頁和三步入門共用。
class GuideDemo extends StatefulWidget {
  const GuideDemo({
    super.key,
    required this.example,
    required this.showScene,
    required this.sceneLabel,
    this.active = true,
    this.showHeading = false,
    this.standardScene = true,
    this.sceneSteps = const [],
    this.explanation,
  });

  final GuideExample example;
  final bool showScene;
  final bool active;
  final bool showHeading;
  final bool standardScene;
  final List<String> sceneSteps;
  final String sceneLabel;
  final String? explanation;

  @override
  State<GuideDemo> createState() => _GuideDemoState();
}

class _GuideDemoState extends State<GuideDemo>
    with
        SingleTickerProviderStateMixin,
        AutomaticKeepAliveClientMixin,
        WidgetsBindingObserver {
  late final AnimationController _playback;
  bool _played = false;
  bool _still = false;

  @override
  bool get wantKeepAlive => true;

  bool get _practice =>
      widget.standardScene && widget.example == GuideExample.lunch;

  @override
  void initState() {
    super.initState();
    _playback = AnimationController(
      vsync: this,
      duration: widget.standardScene
          ? const Duration(milliseconds: 760)
          : const Duration(milliseconds: 2000),
      value: _practice ? 0 : 1,
    )..addStatusListener(_markComplete);
    WidgetsBinding.instance.addObserver(this);
  }

  void _markComplete(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_played) {
      setState(() => _played = true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateMotion();
  }

  @override
  void didChangeAccessibilityFeatures() {
    final before = _still;
    _updateMotion();
    if (before != _still) setState(() {});
  }

  void _updateMotion() {
    _still = guideReduceMotion(context);
    if (_still && _playback.isAnimating) _playback.value = 1;
  }

  @override
  void didUpdateWidget(GuideDemo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active && _playback.isAnimating) _playback.value = 1;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _playback.dispose();
    super.dispose();
  }

  void _play({required bool showScene}) {
    if (_still || !showScene) {
      _playback.stop();
      _playback.value = 1;
    } else {
      _playback.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final showScene = widget.showScene;
    final explanation = widget.explanation;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showScene)
          ExcludeSemantics(
            child: MediaQuery.withNoTextScaling(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: GuideScene(
                    example: widget.example,
                    progress: _playback,
                    label: widget.sceneLabel,
                    standardScene: widget.standardScene,
                    steps: widget.sceneSteps,
                  ),
                ),
              ),
            ),
          ),
        if (widget.showHeading) ...[
          if (showScene) const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text(
              widget.sceneLabel,
              textAlign: TextAlign.center,
              style: ApType.title,
            ),
          ),
        ],
        if (explanation != null) ...[
          const SizedBox(height: 6),
          Text(
            explanation,
            textAlign: TextAlign.center,
            style: ApType.body.copyWith(color: context.ap.text2),
          ),
        ],
        const SizedBox(height: 8),
        Text(
          trKey('uiGuideExample'),
          textAlign: TextAlign.center,
          style: ApType.sub.copyWith(color: context.ap.text2),
        ),
        if (_practice && _played && (_still || !showScene))
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                trKey('uiGuideDone'),
                style: ApType.body.copyWith(color: context.ap.accentText),
              ),
            ),
          )
        else if (_practice || (showScene && !_still))
          ApButton.text(
            label: _played
                ? trKey('uiGuideReplay')
                : _practice
                ? trKey('uiGuidePractice')
                : trKey('uiGuidePlay'),
            icon: _played ? ApIcons.rotateCcw : ApIcons.play,
            onPressed: () => _play(showScene: showScene),
          ),
        if (_practice && showScene && !_still && _played)
          Semantics(
            liveRegion: true,
            label: trKey('uiGuideDone'),
            child: const SizedBox.shrink(),
          ),
      ],
    );
  }
}
