import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_pages.dart';
import '../../ui/ui.dart';
import '../plan/plan_save.dart' show planUncertain;
import '../plan/plan_widgets.dart'
    show PlanFact, PlanFailed, PlanForm, PlanStale;
import '../settings/settings_act.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import 'admin_attention.dart' show Json;

/// 後台的一區：一句說明、唯讀的提醒、幾張卡片。有還沒存的修改時，離開前會問。
class SectionPage extends StatelessWidget {
  const SectionPage({
    super.key,
    required this.title,
    required this.about,
    required this.canWrite,
    required this.onRefresh,
    this.dirty = false,
    this.busy = false,
    required this.children,
    this.second = const [],
  });

  final String title, about;
  final bool canWrite, dirty, busy;
  final Future<void> Function() onRefresh;
  final List<Widget> children;

  /// 平板放在右邊那一欄的卡片，手機接在 [children] 後面。
  final List<Widget> second;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !dirty && !busy,
    onPopInvokedWithResult: (popped, _) async {
      if (popped || busy) return;
      if (await PlanForm.leave(context) && context.mounted) {
        Navigator.of(context).pop();
      }
    },
    child: KeepOpen(
      child: ApScaffold(
        title: title,
        body: SettingsBody(
          onRefresh: onRefresh,
          first: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                about,
                style: ApType.body.copyWith(color: context.ap.text2),
              ),
            ),
            if (!canWrite)
              SettingNotice(
                trKey('uiAdminReadOnlyHere'),
                kind: NoticeKind.info,
              ),
            ...children,
          ],
          second: second,
        ),
      ),
    ),
  );
}

/// 目前的值，一行一項，只能看的人用。
class ValueList extends StatelessWidget {
  const ValueList(this.items, {super.key});

  final List<(String, String)> items;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, value) in items) PlanFact(label, Text(value)),
      ],
    ),
  );
}

/// 一塊資料的三種樣子：讀不到、還在讀、有內容。有舊的內容時先留著，另外說明。
List<Widget> feedCards<T>(Feed<T> feed, List<Widget> Function(T data) build) {
  final data = feed.data;
  if (data == null) {
    return [
      feed.error == null
          ? const ApCard(child: SettingBones(count: 3))
          : PlanFailed(error: feed.error, onRetry: feed.load),
    ];
  }
  return [
    if (feed.error != null)
      PlanStale(
        error: feed.error,
        at: feed.savedAt,
        onRetry: feed.loading ? null : feed.load,
      ),
    ...build(data),
  ];
}

/// 系統設定的一部分：每一區只送自己改過的欄位，才不會用舊的內容蓋掉別人剛改的
/// 另一項。
class SystemSettings {
  final feed = Feed<Json>(ApiClient.instance.adminSystemSettings);
  final act = Act();

  Listenable get changes => Listenable.merge([feed, act]);

  void dispose() {
    feed.dispose();
    act.dispose();
  }

  static bool _same(Object? a, Object? b) => a is List && b is List
      ? a.length == b.length && a.indexed.every((e) => e.$2 == b[e.$1])
      : a == b;

  /// 存 [wanted] 裡和現在不同的欄位。存好以後畫面照伺服器回答的內容。
  Future<bool> save(BuildContext context, Json wanted) async {
    final now = feed.data!;
    final changes = {
      for (final MapEntry(:key, :value) in wanted.entries)
        if (!_same(value, now[key])) key: value,
    };
    final done = await act.run(() async {
      if (changes.isEmpty) return;
      final reply = await ApiClient.instance.updateAdminSystemSettings(changes);
      // 伺服器會整理名單。只拿改過的欄位，回應裡沒有上次更新的時間。
      feed.put({
        ...feed.data!,
        for (final key in changes.keys)
          key: reply.containsKey(key) ? reply[key] : changes[key],
      });
    }, onUnsure: feed.load);
    if (done && context.mounted) {
      apHaptic(ApHaptic.saved);
      apToast(context, trKey('uiAdminActSaved'));
    }
    return done;
  }
}

/// 表單下面：沒存成的原因、存好修改、放棄修改。
class SaveRow extends StatelessWidget {
  const SaveRow({
    super.key,
    required this.act,
    required this.dirty,
    required this.onSave,
    required this.onReset,
    this.mine = true,
  });

  final Act act;
  final bool dirty;

  /// 同一頁有兩張卡時，最近一次存的是不是這一張。不是的話不寫它的原因。
  final bool mine;
  final VoidCallback onSave, onReset;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (dirty && mine && act.problem != null) ...[
        ProblemNotice(act.problem!),
        const SizedBox(height: 12),
      ],
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ApButton(
            label: trKey('uiPlanSaveChanges'),
            busy: act.busy && dirty && mine,
            onPressed: dirty && !act.busy ? onSave : null,
          ),
          if (dirty && !act.busy)
            ApButton.text(label: trKey('uiAdminUndo'), onPressed: onReset),
        ],
      ),
    ],
  );
}

/// 要按「存好修改」才生效的勾選，和馬上生效的開關不同。
class CheckRow extends StatelessWidget {
  const CheckRow({
    super.key,
    required this.title,
    required this.hint,
    required this.value,
    required this.onChanged,
  });

  final String title, hint;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      borderRadius: BorderRadius.circular(ApCorner.control),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: ApLayout.touch),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Transform.translate(
              // 勾選框自己有留白，往左移才和上下的字對齊。
              offset: const Offset(-12, -8),
              child: Checkbox.adaptive(
                value: value,
                activeColor: context.ap.accent,
                checkColor: context.ap.onAccent,
                onChanged: onChanged == null
                    ? null
                    : (next) => onChanged!(next ?? false),
              ),
            ),
            Expanded(
              child: Transform.translate(
                offset: const Offset(-8, 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: ApType.row),
                    Text(
                      hint,
                      style: ApType.sub.copyWith(color: context.ap.text2),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 要做好幾分鐘的工作。離開這一區再回來，還看得到正在做或做完的結果。
class AdminJob extends ChangeNotifier {
  AdminJob._() {
    // 結果裡可能有信箱，換人登入後不能看到上一位的。
    ApiClient.instance.authState.addListener(() {
      if (!ApiClient.instance.isLoggedIn) reset();
    });
  }

  static final stocks = AdminJob._(),
      encrypt = AdminJob._(),
      compress = AdminJob._(),
      mail = AdminJob._(),
      report = AdminJob._();

  bool running = false;
  ({NoticeKind kind, String text})? result;

  int _run = 0;

  void reset() {
    _run++;
    running = false;
    result = null;
    notifyListeners();
  }

  Future<void> start(
    Future<({NoticeKind kind, String text})> Function() work,
  ) async {
    if (running) return;
    final run = ++_run;
    running = true;
    result = null;
    notifyListeners();
    ({NoticeKind kind, String text}) next;
    try {
      next = await work();
    } catch (error) {
      final problem = actProblem(error, unsure: trKey('uiAdminActJobUnsure'));
      next = (
        kind: planUncertain(error) ? NoticeKind.warn : NoticeKind.bad,
        text: problem.text,
      );
    }
    if (run != _run) return;
    running = false;
    result = next;
    notifyListeners();
  }
}

/// 工作的按鈕、正在做的說明與做完的結果。
class JobRow extends StatelessWidget {
  const JobRow({
    super.key,
    required this.job,
    required this.button,
    required this.working,
  });

  final AdminJob job;
  final Widget Function(bool running) button;
  final String working;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: job,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        button(job.running),
        if (job.running)
          Semantics(
            liveRegion: true,
            child: Text(
              working,
              style: ApType.sub.copyWith(color: context.ap.text2),
            ),
          ),
        if (job.result case final result?)
          SettingNotice(result.text, kind: result.kind, live: true),
      ],
    ),
  );
}

/// 一次先看幾筆，按了再多看一些。
const adminPage = 50;
