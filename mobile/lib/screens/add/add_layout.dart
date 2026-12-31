import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../platform/notification_capture.dart';
import '../../ui/ui.dart';
import '../ledger_title.dart' show OtherLedgerNote;
import 'add_form.dart';

/// 記一筆的版面：上面是類型與金額，中間可以捲動，鍵盤固定在最下面。
///
/// 手機橫放時高度不夠，改成左邊內容、右邊鍵盤。
class AddLayout extends StatelessWidget {
  const AddLayout({
    super.key,
    required this.tone,
    this.ledgerId,
    required this.topBar,
    required this.amount,
    required this.content,
    required this.notice,
    required this.keypad,
    required this.onKey,
    required this.onEnter,
  });

  final AddMode tone;

  /// 會存到哪一本帳。App 換到別本時寫出來；[topBar] 自己會寫的不用給。
  final String? ledgerId;
  final Widget topBar;

  /// 參數是「矮螢幕」。
  final Widget Function(bool compact) amount;
  final Widget Function(bool compact) content;
  final Widget? notice;

  /// 參數是一顆鍵的高度。
  final Widget Function(double keyHeight) keypad;

  /// 接實體鍵盤時的輸入。
  final KeyEventResult Function(KeyEvent event) onKey;
  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final media = MediaQuery.of(context);
    final height = media.size.height;
    final wide = height < 560 && media.size.width > height;
    final compact = height < 700;
    final keyHeight = height >= 840
        ? 54.0
        : compact
        ? 48.0
        : 50.0;
    final scroll = SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 4),
      child: content(compact),
    );
    final keys = Padding(
      padding: EdgeInsets.only(
        bottom: media.padding.bottom.clamp(compact ? 8 : 12, 48),
      ),
      child: keypad(wide ? 42 : keyHeight),
    );
    final top = [topBar, if (ledgerId case final id?) OtherLedgerNote(id)];
    final body = wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Column(
                  children: [
                    ...top,
                    Expanded(child: scroll),
                    if (notice case final notice?) _Grow(notice),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    Expanded(child: SingleChildScrollView(child: amount(true))),
                    keys,
                  ],
                ),
              ),
            ],
          )
        : Center(
            // 平板上不把鍵盤拉到整個螢幕寬。
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  ...top,
                  amount(compact),
                  Expanded(child: scroll),
                  if (notice case final notice?) _Grow(notice),
                  keys,
                ],
              ),
            ),
          );
    return Scaffold(
      backgroundColor: p.bg,
      // 店名、搜尋都在另外的面板輸入，這一頁不會被鍵盤推動。
      resizeToAvoidBottomInset: false,
      body: Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          final enter =
              event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter;
          if (!enter) return onKey(event);
          // 焦點在按鈕上時，Enter 是按那顆按鈕。
          if (event is! KeyDownEvent || !node.hasPrimaryFocus) {
            return KeyEventResult.ignored;
          }
          onEnter();
          return KeyEventResult.handled;
        },
        child: Stack(
          children: [
            PositionedDirectional(
              top: 0,
              start: 0,
              end: 0,
              height: tone == AddMode.edit ? 240 : 170,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    // 編輯時整塊是選取中的底色，不會以為在新增。
                    colors: tone == AddMode.edit
                        ? [p.accentSoft, p.accentSoft, p.bg]
                        : [p.pageTint, p.bg],
                    stops: tone == AddMode.edit ? const [0, .7, 1] : null,
                  ),
                ),
              ),
            ),
            SafeArea(bottom: false, child: body),
          ],
        ),
      ),
    );
  }
}

/// 訊息出現時把上面的內容慢慢推開，不會跳一下。收掉時馬上收，不讓打字等動畫。
class _Grow extends StatelessWidget {
  const _Grow(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: apTime(context, ApTime.expand),
    curve: ApTime.ease,
    builder: (_, size, child) => ClipRect(
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: size,
        child: child,
      ),
    ),
    child: child,
  );
}

/// 通知草稿來自哪個 App，以及是不是可能重複。
class NotificationSource extends StatelessWidget {
  const NotificationSource({super.key, required this.draft});

  final NotificationDraft draft;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(ApIcons.receiptText, size: 20, color: p.text2),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(draft.sourceName, style: ApType.row),
                if (draft.possibleDuplicate)
                  Text(
                    trKey('notificationCaptureCompare'),
                    style: ApType.sub.copyWith(color: p.warn),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 帳戶與分類還沒讀到時的骨架。金額照樣可以先打。
class AddSkeleton extends StatelessWidget {
  const AddSkeleton({super.key});

  @override
  Widget build(BuildContext context) => ApSkeleton(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        children: [
          const Row(
            children: [
              ApBone(width: 120, height: 40, radius: ApCorner.control),
              SizedBox(width: 8),
              ApBone(width: 72, height: 40, radius: ApCorner.control),
            ],
          ),
          const SizedBox(height: 48),
          for (var row = 0; row < 2; row++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  for (var i = 0; i < 5; i++)
                    const ApBone(width: 56, height: 60, radius: 16),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}
