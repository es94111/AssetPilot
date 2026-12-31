import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import 'motion.dart';

/// 會增減的幾張卡片：多了一張就把下面推開，少了一張就淡掉再合起來。
///
/// 用 [Widget.key] 分辨是不是同一張。一打開就有的直接顯示，除非給了 [play]。
/// 減少動態效果時直接出現和消失。
class ApCardStack extends StatefulWidget {
  const ApCardStack({
    super.key,
    required this.cards,
    this.gap = 12,
    this.play = false,
  });

  final List<Widget> cards;

  /// 每張下面的間隔，跟著卡片一起出現和消失。
  final double gap;

  /// 一打開就有的也要播，例如剛加入帳本的說明。
  final bool play;

  @override
  State<ApCardStack> createState() => _ApCardStackState();
}

typedef _Shown = ({Widget card, bool leaving});

class _ApCardStackState extends State<ApCardStack> {
  /// 畫面上的，包含正在收起來的。
  late List<_Shown> _shown = [
    for (final card in widget.cards) (card: card, leaving: false),
  ];
  late bool _play = widget.play;

  @override
  void didUpdateWidget(ApCardStack old) {
    super.didUpdateWidget(old);
    _play = true;
    final still = MediaQuery.disableAnimationsOf(context);
    final staying = {for (final card in widget.cards) card.key};
    // 有卡片要收起來，下面的內容會移上來。
    if (_shown.any(
      (item) => !item.leaving && !staying.contains(item.card.key),
    )) {
      apHoldTap(context);
    }
    final coming = [...widget.cards];
    final next = <_Shown>[];
    // 走掉的留在原本的位置收起來，其他的照新的順序。
    for (final (:card, leaving: _) in _shown) {
      if (!staying.contains(card.key)) {
        if (!still) next.add((card: card, leaving: true));
        continue;
      }
      final through = coming.indexWhere((other) => other.key == card.key) + 1;
      for (final card in coming.take(through)) {
        next.add((card: card, leaving: false));
      }
      coming.removeRange(0, through);
    }
    _shown = [...next, for (final card in coming) (card: card, leaving: false)];
  }

  void _gone(Key? key) => setState(
    () => _shown = [
      for (final item in _shown)
        if (!item.leaving || item.card.key != key) item,
    ],
  );

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (:card, :leaving) in _shown)
        _Fold(
          key: ValueKey(card.key),
          open: !leaving,
          play: _play,
          onClosed: () => _gone(card.key),
          child: Padding(
            padding: EdgeInsets.only(bottom: widget.gap),
            child: card,
          ),
        ),
    ],
  );
}

class _Fold extends StatefulWidget {
  const _Fold({
    super.key,
    required this.open,
    required this.play,
    required this.onClosed,
    required this.child,
  });

  final bool open;

  /// 出現時要不要播。
  final bool play;
  final VoidCallback onClosed;
  final Widget child;

  @override
  State<_Fold> createState() => _FoldState();
}

class _FoldState extends State<_Fold> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: ApTime.expand,
    reverseDuration: ApTime.exit,
  )..addStatusListener(_onStatus);
  late final _size = CurvedAnimation(
    parent: _controller,
    curve: ApTime.ease,
    // 不反過來的話，收起來的前半段幾乎不動。
    reverseCurve: ApTime.ease.flipped,
  );
  bool _started = false;

  void _onStatus(AnimationStatus status) {
    if (status.isDismissed) widget.onClosed();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.play && !MediaQuery.disableAnimationsOf(context)) {
      _controller.forward();
    } else {
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(_Fold old) {
    super.didUpdateWidget(old);
    if (old.open == widget.open) return;
    widget.open ? _controller.forward() : _controller.reverse();
  }

  @override
  void dispose() {
    _size.dispose();
    _controller.dispose();
    super.dispose();
  }

  // 正在離開的不能再按，報讀軟體也不用讀。
  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !widget.open,
    child: ExcludeSemantics(
      excluding: !widget.open,
      child: AnimatedBuilder(
        animation: _size,
        builder: (_, child) => ClipRect(
          // 展開完就不裁，卡片的陰影才不會被切掉。
          clipBehavior: _controller.isCompleted ? Clip.none : Clip.hardEdge,
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: _size.value,
            child: child,
          ),
        ),
        child: FadeTransition(
          opacity: _size,
          child: SizedBox(width: double.infinity, child: widget.child),
        ),
      ),
    ),
  );
}
