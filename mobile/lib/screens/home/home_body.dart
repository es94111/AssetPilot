import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ledger_invites.dart';
import '../../ui/ui.dart';
import '../first_entry_card.dart';
import 'home_actions.dart';
import 'home_cards.dart';
import 'home_controller.dart';
import 'home_data.dart';
import 'home_goals.dart';
import 'home_heatmap.dart';
import 'home_invest.dart';
import 'home_recent.dart';
import 'home_spending.dart';
import 'home_start_card.dart';
import 'home_summary.dart';
import 'home_upcoming.dart';
import 'home_worth.dart';

/// 讓首頁延伸到 iPhone 浮起的導覽下面，和 `ApScaffold` 同樣的做法。
/// 首頁的頂欄由天空負責，所以不能直接用 `ApScaffold`。
class HomeUnderlay extends StatelessWidget {
  const HomeUnderlay({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final page = Scaffold(backgroundColor: context.ap.bg, body: child);
    final inset = ApShellInset.maybeOf(context);
    if (inset == null) return page;
    final media = MediaQuery.of(context);
    return LayoutBuilder(
      builder: (context, box) => OverflowBox(
        alignment: Alignment.topCenter,
        minHeight: box.maxHeight + inset,
        maxHeight: box.maxHeight + inset,
        child: MediaQuery(
          data: media.copyWith(
            padding: media.padding.copyWith(bottom: inset),
            viewPadding: media.viewPadding.copyWith(bottom: inset),
          ),
          child: page,
        ),
      ),
    );
  }
}

/// 天空下面的全部內容。
class HomeBody extends StatelessWidget {
  const HomeBody({
    super.key,
    required this.home,
    required this.hidden,
    required this.readOnly,
    required this.offline,
    required this.spendingKey,
    required this.actions,
  });

  final HomeController home;
  final bool hidden, readOnly, offline;

  /// 「看是哪些分類」要捲到這一塊。
  final GlobalKey spendingKey;
  final HomeActions actions;

  static const _gap = 10.0;

  /// 和選的月份無關的：都是「現在」的事。
  static const _now = {'netWorth', 'upcoming', 'invest', 'goals'};

  @override
  Widget build(BuildContext context) {
    final data = home.data;
    final latest = home.latest;
    // 第一次就讀不到：天空裡已經有說明與「再試一次」，下面不放空框。
    if (latest == null) {
      return home.failed ? const SizedBox(height: 200) : const _FirstLoad();
    }
    final notice = data == null ? null : _notice();
    final waiting = LedgerInvites.instance;
    // 正展開著一張時就在上面，不用再列一次。
    final invites = waiting.count > 0 && !waiting.showing;
    final start = home.startCard;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (notice != null) ...[notice, const SizedBox(height: _gap)],
        // 記好第一筆以後，同一張卡換成清單，所以兩種版面都放在同一個位置。
        ApCardStack(
          key: const ValueKey('home-start'),
          gap: _gap,
          cards: [
            if (data != null && start != null)
              HomeStartCard(
                key: const ValueKey('start'),
                data: data,
                start: start,
                hidden: hidden,
                actions: actions,
              ),
          ],
        ),
        // 什麼都還沒有的新帳號：只說怎麼開始，不排一整頁空的卡片。
        if (data != null && data.fresh)
          ..._newcomer(data, invites: invites, guided: start != null)
        else
          _modules(latest, invites: invites),
      ],
    );
  }

  List<Widget> _newcomer(
    HomeData data, {
    required bool invites,
    required bool guided,
  }) => [
    if (invites) ...[
      HomeTodoRow(
        todo: data.todo,
        kinds: const [HomeTodoKind.invites],
        actions: actions,
      ),
      const SizedBox(height: _gap),
    ],
    if (!guided) _firstEntry(),
  ];

  /// 共用帳本，或伺服器還沒有引導卡。
  Widget _firstEntry() {
    final (title, hint) = readOnly
        ? ('uiHomeWelcomeViewer', 'uiHomeWelcomeViewerHint')
        : ApiClient.instance.isPersonalLedger
        ? ('uiHomeWelcomeTitle', 'uiHomeWelcomeHint')
        : ('uiHomeWelcomeShared', 'uiHomeWelcomeSharedHint');
    return FirstEntryCard(
      title: trKey(title),
      hint: trKey(hint),
      onAdd: readOnly ? null : actions.addTransaction,
      onImport: readOnly ? null : actions.openImport,
      onGuide: actions.openGuide,
    );
  }

  Widget _modules(HomeData latest, {required bool invites}) {
    final data = home.data;
    // 這個月讀不到，而且沒有上次的內容：原因寫在天空裡，下面只留和月份無關的。
    final missing = data == null && home.failed;
    final visible = home.layout.visible.toList();
    final modules = [
      for (final id in visible)
        if (!missing || _now.contains(id)) id,
    ];
    final todo = (data ?? latest).todo;
    final kinds = todoKinds(todo, readOnly: readOnly, invites: invites);
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final wide = box.maxWidth >= ApLayout.tablet && scale < 1.6;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!missing)
              HomeSummaryCard(
                data: data,
                current: data?.current ?? home.isCurrent,
                worth: visible.contains('netWorth') ? latest.worth : null,
                actions: actions,
              ),
            if (kinds.isNotEmpty) ...[
              if (!missing) const SizedBox(height: _gap),
              HomeTodoRow(todo: todo, kinds: kinds, actions: actions),
            ],
            if (visible.isEmpty) ...[
              const SizedBox(height: _gap),
              ApCard(
                child: Text(
                  trKey('uiHomeAllHidden'),
                  textAlign: TextAlign.center,
                  style: ApType.body.copyWith(color: context.ap.text2),
                ),
              ),
            ],
            if (wide) _columns(modules) else _stack(modules, wide: false),
            const SizedBox(height: 8),
            _Footer(savedAt: home.savedAt, onEdit: actions.editHome),
          ],
        );
      },
    );
  }

  Widget? _notice() {
    if (!home.failed && !home.waitingFresh) return null;
    final time = homeTime(home.savedAt!);
    return HomeStaleNotice(
      text: trKey(
        home.loading
            ? 'uiAppHomeWaiting'
            : home.serverOld
            ? 'uiAppOldServerStale'
            : offline
            ? 'uiHomeStaleOffline'
            : 'uiHomeStaleFailed',
        {'time': time},
      ),
      onRetry: home.loading ? null : actions.retry,
    );
  }

  Widget _stack(Iterable<String> ids, {required bool wide}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final id in ids) ...[
        const SizedBox(height: _gap),
        KeyedSubtree(key: ValueKey('home-$id'), child: _module(id, wide)),
      ],
    ],
  );

  // 左邊看這個月花了什麼，右邊看手上有多少、接下來要付什麼。
  Widget _columns(List<String> ids) {
    const leftIds = {'recent', 'spending', 'invest'};
    final left = ids.where(leftIds.contains).toList();
    final right = ids.where((id) => !leftIds.contains(id)).toList();
    if (left.isEmpty || right.isEmpty) return _stack(ids, wide: true);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _stack(left, wide: true)),
        const SizedBox(width: 16),
        Expanded(child: _stack(right, wide: true)),
      ],
    );
  }

  Widget _module(String id, bool wide) {
    final data = home.data, latest = home.latest!;
    return switch (id) {
      'recent' => HomeRecent(
        data: data,
        count: wide ? 5 : 3,
        readOnly: readOnly,
        actions: actions,
      ),
      'spending' => HomeSpending(
        key: spendingKey,
        data: data,
        hidden: hidden,
        actions: actions,
      ),
      'netWorth' => HomeWorthCard(
        worth: latest.worth,
        history: home.worth,
        hidden: hidden,
        readOnly: readOnly,
        onRetry: () => home.retry(home.worth),
        actions: actions,
      ),
      'upcoming' => HomeUpcomingCard(
        upcoming: latest.upcoming,
        hidden: hidden,
        actions: actions,
      ),
      'heatmap' => HomeHeatmap(
        data: data,
        month: home.month,
        hidden: hidden,
        actions: actions,
      ),
      'invest' => HomeInvestCard(
        readOnly: readOnly,
        section: home.invest,
        onRetry: () => home.retry(home.invest),
        actions: actions,
      ),
      _ => HomeGoalsCard(
        readOnly: readOnly,
        hidden: hidden,
        section: home.goals,
        onRetry: () => home.retry(home.goals),
        actions: actions,
      ),
    };
  }
}

/// 帳本時區的時間：今天只寫時間，其他天加上日期。
String homeTime(DateTime at) {
  final now = LedgerClock.now();
  at = LedgerClock.at(at);
  String two(int n) => n.toString().padLeft(2, '0');
  final clock = '${two(at.hour)}:${two(at.minute)}';
  final sameDay =
      at.year == now.year && at.month == now.month && at.day == now.day;
  return sameDay ? clock : '${at.month}/${at.day} $clock';
}

class _Footer extends StatelessWidget {
  const _Footer({required this.savedAt, required this.onEdit});

  final DateTime? savedAt;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      ApButton.text(
        label: trKey('uiAppHomeEdit'),
        icon: ApIcons.slidersHorizontal,
        onPressed: onEdit,
      ),
      if (savedAt != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            trKey('uiHomeUpdated', {'time': homeTime(savedAt!)}),
            style: ApType.sub.copyWith(color: context.ap.text2),
          ),
        ),
    ],
  );
}

/// 第一次讀取的骨架，高度和小卡、最近交易差不多，換上內容時不會跳。
class _FirstLoad extends StatelessWidget {
  const _FirstLoad();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ApCard(
        padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
        child: ApSkeleton(
          child: Row(
            children: [
              for (var i = 0; i < 2; i++)
                const Expanded(
                  child: SizedBox(
                    height: 48,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        ApBone(width: 56, height: 12),
                        ApBone(width: 96, height: 20),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: HomeBody._gap),
      ApCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ApCardHeader(title: trKey('uiAppHomeRecent')),
            ApSkeleton.rows(count: 3),
          ],
        ),
      ),
    ],
  );
}
