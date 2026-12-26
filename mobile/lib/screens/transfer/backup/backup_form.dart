import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../ledger_pages.dart';
import '../../../ui/ui.dart';
import '../../plan/plan_widgets.dart' show PlanError;

/// 下載、上傳、還原共用的整頁表單。送出的時候整頁鎖住，不能離開。
class BackupForm extends StatelessWidget {
  const BackupForm({
    super.key,
    required this.title,
    required this.action,
    required this.onGo,
    required this.busy,
    required this.children,
    this.error,
    this.status,
    this.progress,
    this.danger = false,
  });

  final String title;

  /// 按鈕的文字。
  final String action;

  /// 還不能按時是 null。
  final VoidCallback? onGo;
  final bool busy, danger;
  final List<Widget> children;

  /// 沒有做成的原因。
  final String? error;

  /// 正在做什麼，做的時候才有。
  final String? status;

  /// 0 到 1，不知道總共多少時是 null。
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return PopScope(
      canPop: !busy,
      child: KeepOpen(
        child: ApScaffold(
          title: title,
          bottom: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: ApLayout.form - 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (error != null) PlanError(error!),
                  if (busy && status != null) ...[
                    // 報讀只說正在做什麼，不會每動一下就念一次數字。
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        status!,
                        style: ApType.body.copyWith(color: p.text2),
                      ),
                    ),
                    if (progress != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 8,
                            color: p.accent,
                            backgroundColor: p.surface2,
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                  ],
                  danger
                      ? ApButton.dangerSolid(
                          label: action,
                          large: true,
                          busy: busy,
                          onPressed: onGo,
                        )
                      : ApButton(
                          label: action,
                          large: true,
                          busy: busy,
                          onPressed: onGo,
                        ),
                ],
              ),
            ),
          ),
          body: AbsorbPointer(
            absorbing: busy,
            child: LayoutBuilder(
              builder: (context, box) {
                final side = ((box.maxWidth - ApLayout.form) / 2).clamp(
                  0.0,
                  double.infinity,
                );
                return ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(side + 16, 8, side + 16, 24),
                  children: [
                    for (final (index, child) in children.indexed) ...[
                      if (index > 0) const SizedBox(height: 16),
                      child,
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 蓋住底部導覽，送出的時候才不能切到別頁繼續改帳。
Future<T?> openOver<T>(BuildContext context, Widget page) => Navigator.of(
  context,
  rootNavigator: true,
).push<T>(MaterialPageRoute(builder: (_) => page));

/// 畫面打開時每十秒做一次 [refresh]，App 在背景時停下來，回來馬上做。
mixin AskEveryTen<T extends StatefulWidget> on State<T> {
  Timer? _timer;
  late final AppLifecycleListener _life;

  void refresh();

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onHide: _stop, onShow: _start);
    _start();
  }

  @override
  void dispose() {
    _life.dispose();
    _stop();
    super.dispose();
  }

  void _start() {
    _stop();
    refresh();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      // 上面蓋著別頁時不用一直問。
      if (ModalRoute.of(context)?.isCurrent ?? true) refresh();
    });
  }

  void _stop() => _timer?.cancel();
}
