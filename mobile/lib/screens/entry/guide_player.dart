import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'guide_stage.dart';

/// 示範目前的狀態。
enum GuidePlayback { playing, paused, ended }

/// 三步的示範。播一次就停，不循環。可以暫停、重播，或直接按某一步。
///
/// 捲出畫面、被別頁蓋住、App 到背景會自己停，回來再接著播。減少動態效果時改成
/// 每一步一張圖，不會動。
class GuidePlayer extends StatefulWidget {
  const GuidePlayer({
    super.key,
    required this.timeline,
    required this.steps,
    this.auto = true,
    this.hour,
  });

  final GuideTimeline timeline;
  final List<String> steps;

  /// 使用者自己打開的課才自動播。
  final bool auto;
  final double? hour;

  @override
  State<GuidePlayer> createState() => GuidePlayerState();
}

class GuidePlayerState extends State<GuidePlayer>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late final AnimationController _clock;
  late final Animation<double> _time;
  late final AppLifecycleListener _life;
  final _frame = GlobalKey();
  ScrollPosition? _scroll;
  bool _awake = true;

  /// 是使用者想播，還是只是暫時看不到。
  late bool _wants = widget.auto;
  late GuidePlayback _state =
      widget.auto ? GuidePlayback.playing : GuidePlayback.paused;
  int _step = 0;

  /// 捲得比較遠時，清單會把這一格丟掉。留著才能從停的地方接著播。
  @override
  bool get wantKeepAlive => true;

  @visibleForTesting
  GuidePlayback get state => _state;
  @visibleForTesting
  double get time => _time.value;

  @override
  void initState() {
    super.initState();
    final total = widget.timeline.total;
    _clock = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: total.round()),
    )..addListener(_follow);
    _time = _clock.drive(Tween(begin: 0, end: total));
    // 到背景時引擎不再畫，但時間照走，回來會直接跳到後面，所以要自己停。
    _life = AppLifecycleListener(
      onStateChange: (state) {
        _awake = state == AppLifecycleState.resumed;
        _sync();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scroll = Scrollable.maybeOf(context)?.position;
    if (scroll != _scroll) {
      _scroll?.removeListener(_later);
      _scroll = scroll?..addListener(_later);
    }
    // 被別頁蓋住或換到別的分頁時 TickerMode 會關掉。
    TickerMode.valuesOf(context);
    _later();
  }

  /// 捲動通知來的時候還沒重新排版，位置是舊的，要等這一幀排好再看。
  void _later() => WidgetsBinding.instance.addPostFrameCallback((_) => _sync());

  @override
  void dispose() {
    _scroll?.removeListener(_later);
    _life.dispose();
    _clock.dispose();
    super.dispose();
  }

  bool get _visible {
    final box = _frame.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final area = MediaQuery.sizeOf(context);
    final at = box.localToGlobal(Offset.zero) & box.size;
    final seen = at.intersect(Offset.zero & area);
    return seen.height > 0 && seen.height >= box.size.height * .35;
  }

  void _sync() {
    if (!mounted || !_wants) return;
    if (_awake && TickerMode.valuesOf(context).enabled && _visible) {
      if (!_clock.isAnimating) _clock.forward();
    } else {
      _clock.stop();
    }
  }

  void _follow() {
    final t = _time.value, steps = widget.timeline.steps;
    var step = steps.lastIndexWhere((s) => s.start <= t + 1);
    if (step < 0) step = 0;
    final ended = _clock.isCompleted;
    if (ended) _wants = false;
    final state = ended ? GuidePlayback.ended : _state;
    // 只有換步或播完才重建，中間每一幀都只重畫舞台。
    if (step != _step || state != _state) {
      setState(() {
        _step = step;
        _state = state;
      });
    }
  }

  /// 使用者按了播放。字放大時圖可能在畫面外面，先捲回來；看得到才開始播。
  void _play() {
    _wants = true;
    setState(() => _state = GuidePlayback.playing);
    _sync();
    final frame = _frame.currentContext;
    if (frame == null) return;
    // 本來就看得到的不會動，只有在上面或下面的那一邊會捲。
    for (final edge in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      unawaited(
        Scrollable.ensureVisible(
          frame,
          duration: apTime(context, ApTime.sheet),
          curve: ApTime.ease,
          alignmentPolicy: edge,
        ),
      );
    }
  }

  void _start(double at) {
    _clock.value = at / widget.timeline.total;
    _play();
  }

  void _toggle() {
    switch (_state) {
      case GuidePlayback.ended:
        _start(0);
      case GuidePlayback.playing:
        _wants = false;
        _clock.stop();
        setState(() => _state = GuidePlayback.paused);
      case GuidePlayback.paused:
        _play();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = context.ap;
    if (MediaQuery.disableAnimationsOf(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, step) in widget.steps.indexed) ...[
            if (i > 0) const SizedBox(height: 16),
            GuideStage(
              timeline: widget.timeline,
              time: AlwaysStoppedAnimation(widget.timeline.steps[i].still),
              hour: widget.hour,
            ),
            const SizedBox(height: 8),
            _StepRow(index: i, text: step, current: true),
          ],
        ],
      );
    }
    final (icon, label) = switch (_state) {
      GuidePlayback.playing => (ApIcons.pause, 'uiGuidePause'),
      GuidePlayback.paused => (ApIcons.play, 'uiGuidePlay'),
      GuidePlayback.ended => (ApIcons.rotateCcw, 'uiGuideReplay'),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KeyedSubtree(
          key: _frame,
          child: GuideStage(
            timeline: widget.timeline,
            time: _time,
            hour: widget.hour,
          ),
        ),
        // 控制放在圖外面，才不會蓋住示範的按鈕。
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            ApButton.text(
              label: trKey(label),
              icon: icon,
              onPressed: _toggle,
            ),
            Text(
              trKey('uiGuideExample'),
              style: ApType.sub.copyWith(color: p.text2),
            ),
          ],
        ),
        for (final (i, step) in widget.steps.indexed)
          Semantics(
            button: true,
            selected: i == _step,
            child: Material(
              color: i == _step ? p.accentSoft : p.surface.withValues(alpha: 0),
              borderRadius: BorderRadius.circular(ApCorner.control),
              child: InkWell(
                borderRadius: BorderRadius.circular(ApCorner.control),
                onTap: () => _start(widget.timeline.steps[i].start),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  child: _StepRow(
                    index: i,
                    text: step,
                    current: i == _step,
                    done: i < _step || _state == GuidePlayback.ended,
                    meter: i != _step
                        ? null
                        : _time.drive(
                            _Share(
                              widget.timeline.steps[i].start,
                              widget.timeline.steps[i].still,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 這一步播了幾成。
class _Share extends Animatable<double> {
  _Share(this.start, this.end);
  final double start, end;

  @override
  double transform(double t) => ((t - start) / (end - start)).clamp(0, 1);
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.index,
    required this.text,
    this.current = false,
    this.done = false,
    this.meter,
  });

  final int index;
  final String text;
  final bool current;
  final bool done;
  final Animation<double>? meter;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final filled = current || done;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: filled ? p.text : p.surface,
              border: Border.all(
                color: filled ? p.text : p.lineStrong,
                width: 1.5,
              ),
            ),
            child: MediaQuery.withNoTextScaling(
              child: done && !current
                  ? Icon(ApIcons.check, size: 15, color: p.surface)
                  : Text(
                      '${index + 1}',
                      style: ApType.sub.copyWith(
                        fontWeight: FontWeight.w700,
                        color: filled ? p.surface : p.text2,
                      ),
                    ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                text,
                style: ApType.row.copyWith(
                  color: filled ? p.text : p.text2,
                  fontWeight: current ? FontWeight.w600 : null,
                ),
              ),
              const SizedBox(height: 5),
              // 進度的位置先留著，換步時文字才不會上下跳。
              SizedBox(
                height: 3,
                child: meter == null
                    ? null
                    : ExcludeSemantics(
                        child: CustomPaint(
                          painter: _MeterPainter(
                            meter!,
                            p.text,
                            p.text.withValues(alpha: .16),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MeterPainter extends CustomPainter {
  _MeterPainter(this.share, this.fill, this.track) : super(repaint: share);

  final Animation<double> share;
  final Color fill, track;

  @override
  void paint(Canvas canvas, Size size) {
    RRect bar(double width) => RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, width, size.height),
      const Radius.circular(2),
    );
    canvas
      ..drawRRect(bar(size.width), Paint()..color = track)
      ..drawRRect(bar(size.width * share.value), Paint()..color = fill);
  }

  @override
  bool shouldRepaint(_MeterPainter old) =>
      old.share != share || old.fill != fill || old.track != track;
}

/// 首頁引導卡的小圖：出現時播一次就停在最後，不到五秒，所以不需要暫停鍵。
///
/// [name] 是 `assets/guide/card-*.json` 的名稱，例如 `budget-1`（做這件事以前已經完成一件）。
class GuideCardArt extends StatefulWidget {
  const GuideCardArt({
    super.key,
    required this.timeline,
    this.values = const {},
    this.hour,
  });

  final GuideTimeline timeline;

  /// 使用者自己的金額與名稱，不可以放示範值。
  final Map<String, String> values;
  final double? hour;

  @override
  State<GuideCardArt> createState() => _GuideCardArtState();
}

class _GuideCardArtState extends State<GuideCardArt>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.timeline.total.round()),
  );
  late final _time = _clock.drive(Tween(begin: 0.0, end: widget.timeline.total));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.value = 1;
    } else if (!_clock.isAnimating && !_clock.isCompleted) {
      _clock.forward();
    }
  }

  @override
  void didUpdateWidget(GuideCardArt old) {
    super.didUpdateWidget(old);
    if (old.timeline == widget.timeline) return;
    _clock.duration = Duration(milliseconds: widget.timeline.total.round());
    MediaQuery.disableAnimationsOf(context) ? _clock.value = 1 : _clock.forward(from: 0);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GuideStage(
    timeline: widget.timeline,
    time: _time,
    values: widget.values,
    hour: widget.hour,
  );
}
