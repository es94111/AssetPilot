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
                  child: _Demo(
                    lesson: lesson,
                    active: active,
                    showScene: showScene,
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

/// 按了才播，播一次就停。動畫只更新示範區。
class _Demo extends StatefulWidget {
  const _Demo({
    required this.lesson,
    required this.active,
    required this.showScene,
  });

  final GuideLesson lesson;
  final bool active, showScene;

  @override
  State<_Demo> createState() => _DemoState();
}

class _DemoState extends State<_Demo>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late final _playback = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 760),
    value: _practice ? 0 : 1,
  )..addStatusListener(_markComplete);
  bool _played = false;
  bool _still = false;

  @override
  bool get wantKeepAlive => true;

  /// 第一步讓人按下去試記，其他兩步直接看結果。
  bool get _practice => widget.lesson.example == GuideExample.lunch;

  void _markComplete(AnimationStatus status) {
    if (status.isCompleted && !_played) setState(() => _played = true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still && _playback.isAnimating) _playback.value = 1;
  }

  @override
  void didUpdateWidget(_Demo old) {
    super.didUpdateWidget(old);
    if (!widget.active && _playback.isAnimating) _playback.value = 1;
  }

  @override
  void dispose() {
    _playback.dispose();
    super.dispose();
  }

  void _play() {
    if (_still || !widget.showScene) {
      _playback.value = 1;
    } else {
      _playback.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final showScene = widget.showScene;
    final (example: example, title: title, body: body) = widget.lesson;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showScene) ...[
          ExcludeSemantics(
            child: MediaQuery.withNoTextScaling(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: GuideScene(example: example, progress: _playback),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Semantics(
          header: true,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: ApType.title,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          body,
          textAlign: TextAlign.center,
          style: ApType.body.copyWith(color: context.ap.text2),
        ),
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
            onPressed: _play,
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
