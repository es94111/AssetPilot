import 'package:material_ui/material_ui.dart';

import '../../../l10n.dart';
import '../../../ui/ui.dart';
import '../settings_feed.dart';
import 'connect_words.dart';

/// 清單的一列：中性的圖示、名稱、幾行說明，按下去打開內容。
class ConnectRow extends StatelessWidget {
  const ConnectRow({
    super.key,
    required this.icon,
    required this.title,
    required this.details,
    required this.onTap,
    this.quiet = false,
  });

  final IconData icon;
  final String title;
  final List<Widget> details;
  final VoidCallback onTap;

  /// 停用的，名稱顏色淡一點。
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  ApIconBadge(icon: icon),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DefaultTextStyle.merge(
                      style: ApType.sub.copyWith(color: p.text2),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: ApType.row.copyWith(
                              color: quiet ? p.text2 : p.text,
                            ),
                          ),
                          ...details,
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(ApIcons.chevronRight, size: 18, color: p.text3),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 平常收起來的內容，按標題打開。
class Fold extends StatefulWidget {
  const Fold({
    super.key,
    required this.title,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  final String title;
  final Widget child;
  final EdgeInsets padding;

  @override
  State<Fold> createState() => _FoldState();
}

class _FoldState extends State<Fold> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        button: true,
        expanded: _open,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => setState(() => _open = !_open),
            borderRadius: BorderRadius.circular(ApCorner.control),
            child: Container(
              constraints: const BoxConstraints(minHeight: ApLayout.touch),
              padding: widget.padding + const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(child: Text(widget.title, style: ApType.row)),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: _open ? .5 : 0,
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : ApTime.expand,
                    child: Icon(
                      ApIcons.chevronDown,
                      size: 18,
                      color: context.ap.text2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      ApExpand(
        open: _open,
        child: Padding(
          padding: widget.padding + const EdgeInsets.only(bottom: 8),
          child: widget.child,
        ),
      ),
    ],
  );
}

/// 一組勾選框，按「存好」才生效。
class Checks extends StatelessWidget {
  const Checks({
    super.key,
    required this.label,
    required this.options,
    required this.selected,
    required this.onToggle,
    this.error,
  });

  final String label;
  final List<ConnectOption> options;
  final List<String> selected;
  final ValueChanged<String> onToggle;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            label,
            style: ApType.body.copyWith(
              fontSize: 14,
              height: 20 / 14,
              fontWeight: FontWeight.w500,
              color: p.text2,
            ),
          ),
        ),
        if (error != null)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(ApIcons.circleAlert, size: 18, color: p.danger),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      error!,
                      style: ApType.sub.copyWith(color: p.danger),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 4),
        for (final (value, name) in options)
          CheckRow(
            trKey(name),
            value: selected.contains(value),
            onChanged: (_) => onToggle(value),
          ),
      ],
    );
  }
}

/// 一列勾選框，整列都可以按。
class CheckRow extends StatelessWidget {
  const CheckRow(
    this.label, {
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    // 整列自己是一個朗讀單位。用合併的話，很長的清單捲到一半時報讀會出錯。
    container: true,
    checked: value,
    label: label,
    onTap: () => onChanged(!value),
    excludeSemantics: true,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => onChanged(!value),
        borderRadius: BorderRadius.circular(ApCorner.control),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: ApLayout.touch),
          child: Row(
            children: [
              // 勾選框自己有留白，往左移才和上下的字對齊。
              Transform.translate(
                offset: const Offset(-12, 0),
                child: Checkbox.adaptive(
                  value: value,
                  activeColor: context.ap.accent,
                  checkColor: context.ap.onAccent,
                  // iPhone 預設的框線太淡，看不出可以勾。
                  side: BorderSide(color: context.ap.lineStrong, width: 1.5),
                  onChanged: (next) => onChanged(next ?? false),
                ),
              ),
              Expanded(
                child: Transform.translate(
                  offset: const Offset(-8, 0),
                  child: Text(label, style: ApType.body),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 打開一筆的內容時跟著清單更新。別的地方已經刪掉或撤銷時，自己關掉。
mixin FollowsFeed<W extends StatefulWidget, T extends Object> on State<W> {
  List<Feed<Object?>> get feeds;

  /// 清單上現在的這一筆，不在了是 null。
  T? find();

  /// 最後看到的樣子。
  late T item;

  @override
  void initState() {
    super.initState();
    for (final feed in feeds) {
      feed.addListener(_follow);
    }
  }

  @override
  void dispose() {
    for (final feed in feeds) {
      feed.removeListener(_follow);
    }
    super.dispose();
  }

  void _follow() {
    if (!mounted) return;
    final now = find();
    if (now != null) {
      setState(() => item = now);
    } else if (feeds.every((feed) => !feed.loading && feed.error == null)) {
      apClose(context);
    }
  }
}
