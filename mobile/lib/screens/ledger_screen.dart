import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../ledger_invites.dart';
import '../ledger_pages.dart';
import '../ui/ui.dart';
import 'ledger_title.dart' show knownLedgerOptions;
import 'plan/plan_widgets.dart' show PlanFailed, PlanStale, planTwoColumns;
import 'settings/edit_sheet.dart';
import 'settings/invite_area.dart';
import 'settings/ledger_detail.dart';
import 'settings/ledger_model.dart';
import 'settings/ledger_sheets.dart';
import 'settings/settings_feed.dart';
import 'settings/settings_parts.dart';

/// 共享帳本的用戶端模型（issue #281）。對應 `GET /api/ledgers` 的單一項目。
class LedgerOption {
  final String id;
  final String name;
  final bool isShared;
  final bool isPersonal;
  final String role; // owner / editor / viewer
  final int memberCount;

  const LedgerOption({
    required this.id,
    required this.name,
    required this.isShared,
    required this.isPersonal,
    required this.role,
    required this.memberCount,
  });

  factory LedgerOption.fromJson(Map<String, dynamic> j) => LedgerOption(
    id: '${j['id'] ?? ''}',
    name: '${j['name'] ?? ''}',
    isShared: j['isShared'] == true,
    isPersonal: j['isPersonal'] == true,
    role: '${j['role'] ?? 'editor'}',
    memberCount: (j['memberCount'] as num?)?.toInt() ?? 0,
  );

  /// 個人帳本一律寫「個人帳本」，伺服器給的名稱是英文。
  String get displayName =>
      isPersonal || name.isEmpty ? trKey('ledgerPersonal') : name;

  /// viewer 只能讀取；寫入入口一律隱藏（伺服器端同樣會拒絕）。
  bool get readOnly => role == 'viewer';

  String get roleLabel => switch (role) {
    'owner' => trKey('ledgerOwner'),
    'viewer' => trKey('ledgerViewer'),
    _ => trKey('ledgerEditor'),
  };
}

/// 帳本與成員：每一本右邊按一下就換過去；點帳本只是看有誰、能做什麼，不會換掉
/// 現在用的那一本。平板左邊選、右邊看。
///
/// 換帳本後 App 其他頁一律重新讀取，不留下前一本的內容——帳本範圍由 ApiClient 的
/// `x-ledger-id` 決定（見 lib/api_client.dart）。
class LedgerScreen extends StatefulWidget {
  final String? invitationToken;

  /// 從擁有者傳的網址（`invited=1`）或「看邀請」來的。這個帳號沒有邀請時，要說明原因。
  final bool invited;

  /// 直接看這一本有誰。手機上這一頁就是它的內容，平板在右邊。
  final String? viewing;

  /// 連結處理完了：加入、拒絕、按了「晚點再說」，或看過不能用的原因。
  final VoidCallback? onInvitationClosed;
  final VoidCallback? onLedgerChanged;
  const LedgerScreen({
    super.key,
    this.invitationToken,
    this.invited = false,
    this.viewing,
    this.onInvitationClosed,
    this.onLedgerChanged,
  });

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  final _api = ApiClient.instance;
  late final _feed = Feed(_load);

  /// 在別的地方換了帳本，「現在用這本」要跟著換。
  late final _changes = Listenable.merge([_feed, _api.activeLedgerChanges]);

  /// 平板右邊正在看哪一本，空字串是現在用的那一本。
  late String _viewing = widget.viewing ?? '';

  /// 平板讀到帳本以後會換一種排法，邀請讀到哪裡、按了什麼要跟著過去。
  final _inviteArea = GlobalKey();

  @override
  void initState() {
    super.initState();
    // 要直接看某一本時，先用已經知道的清單，不用等。
    if (widget.viewing != null) {
      final known = knownLedgerOptions();
      if (known.any((ledger) => ledger.id == widget.viewing)) _feed.put(known);
    }
    unawaited(_feed.load());
  }

  @override
  void dispose() {
    _feed.dispose();
    super.dispose();
  }

  Future<List<LedgerOption>> _load() async {
    final selectedId = _api.activeLedgerId;
    final rows = await _api.ledgers();
    // 選取的帳本若已失效（離開／被移除／已刪除），安全地退回個人帳本，
    // 避免後續請求持續帶著已無權限的帳本 id。
    if (mounted && await _api.resetMissingActiveLedger(selectedId, rows)) {
      if (mounted) widget.onLedgerChanged?.call();
    }
    return [
      for (final row in rows)
        LedgerOption.fromJson((row as Map).cast<String, dynamic>()),
    ];
  }

  /// 沒選過帳本時代號是空字串，就是個人帳本。
  bool _active(LedgerOption ledger) =>
      ledger.id == _api.activeLedgerId ||
      (ledger.isPersonal && _api.isPersonalLedger);

  void _say(String text, [ApToastKind kind = ApToastKind.success]) {
    if (mounted) apToast(context, text, kind: kind);
  }

  Future<void> _use(LedgerOption ledger) async {
    if (_active(ledger)) return;
    await _api.setActiveLedgerId(ledger.id, readOnly: ledger.readOnly);
    widget.onLedgerChanged?.call();
    if (!mounted) return;
    setState(() {});
    _sayUsing(ledger.displayName, readOnly: ledger.readOnly);
  }

  void _sayUsing(String name, {required bool readOnly}) => _say(
    trKey(readOnly ? 'uiAppSettingsNowViewing' : 'uiAppSettingsNowUsing', {
      'name': name,
    }),
    readOnly ? ApToastKind.plain : ApToastKind.success,
  );

  /// 建立或加入之後，接下來就用這一本。
  Future<void> _adopt(String id, {bool readOnly = false}) async {
    await _api.setActiveLedgerId(id, readOnly: readOnly);
    widget.onLedgerChanged?.call();
    if (!mounted) return;
    setState(() => _viewing = '');
    await _feed.load();
  }

  /// 加入以後要看的是帳，不是成員，所以關掉這一頁，露出那本帳的首頁。
  ///
  /// 下面還有填到一半的表單時留在這裡，說一聲就好，返回就是那張表單。
  Future<void> _enter(JoinedLedger ledger, {required bool welcome}) async {
    await LedgerInvites.instance.enter(ledger, welcome: welcome);
    if (!mounted) return;
    final pages = OpenPages.of(context), route = ModalRoute.of(context);
    if (pages == null || route == null || !pages.hasBelow(route)) {
      return apClose(context);
    }
    if (welcome) {
      _say(trKey('uiLedgersWelcomeTitle', {'ledger': ledger.name}));
    } else {
      _sayUsing(ledger.name, readOnly: ledger.readOnly);
    }
    await _feed.load();
  }

  Future<void> _refresh() =>
      [_feed.load(), LedgerInvites.instance.refresh(force: true)].wait;

  void _create() {
    var id = '';
    openSheet<void>(
      context,
      (_) => LedgerNameSheet(
        page: context,
        title: trKey('uiLedgersCreate'),
        hint: trKey('uiLedgersCreateHint'),
        submitLabel: trKey('uiLedgersCreateButton'),
        save: (name) async =>
            id = '${(await _api.createLedger(name))['id'] ?? ''}',
        unsure: trKey('uiLedgersCreateUnsure'),
        onUnsure: _feed.load,
        onSaved: (name) async {
          if (id.isNotEmpty) await _adopt(id);
          _say(trKey('uiAppSettingsLedgerCreated', {'name': name}));
        },
      ),
    );
  }

  /// 離開或刪除了。剛才用的就是它的話，換回個人帳本。
  Future<void> _gone(LedgerOption ledger, String message) async {
    if (_active(ledger)) {
      final personal = _feed.data?.where((l) => l.isPersonal).firstOrNull;
      await _api.setActiveLedgerId(personal?.id ?? '');
      widget.onLedgerChanged?.call();
    }
    if (!mounted) return;
    setState(() => _viewing = '');
    await _feed.load();
    _say(message);
  }

  void _open(LedgerOption ledger, bool wide) {
    if (wide) return setState(() => _viewing = ledger.id);
    Navigator.of(context).push(
      ApPageRoute<void>(
        builder: (pageContext) => KeepOpen(
          child: ListenableBuilder(
            listenable: _changes,
            // 在這一頁改名或移交後，要顯示新的內容。
            builder: (_, _) => _alone(
              _feed.data?.where((l) => l.id == ledger.id).firstOrNull ?? ledger,
              onGone: () => apClose(pageContext),
            ),
          ),
        ),
      ),
    );
  }

  /// 手機上單獨一頁的內容。
  Widget _alone(LedgerOption ledger, {VoidCallback? onGone}) => _detail(
    ledger,
    onGone: onGone,
    builder: (context, cards, reload) => ApScaffold(
      title: trKey('uiSettingsHomeLedgers'),
      body: SettingsBody(onRefresh: reload, first: cards),
    ),
  );

  Widget _detail(
    LedgerOption ledger, {
    VoidCallback? onGone,
    required Widget Function(
      BuildContext,
      List<Widget>,
      Future<void> Function(),
    )
    builder,
  }) => LedgerDetail(
    key: ValueKey('ledger-detail-${ledger.id}'),
    ledger: ledger,
    active: _active(ledger),
    onUse: () async {
      await _use(ledger);
      // 單獨一頁時，那一頁要跟著改成「現在用這本」。
      _feed.put(_feed.data ?? const []);
    },
    onChanged: _feed.load,
    onGone: (message) {
      onGone?.call();
      unawaited(_gone(ledger, message));
    },
    builder: builder,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= planTwoColumns && !bigText(context);
      return ListenableBuilder(
        listenable: _changes,
        builder: (context, _) {
          final only = wide || widget.viewing == null
              ? null
              : _feed.data?.where((l) => l.id == widget.viewing).firstOrNull;
          // 離開或刪除以後就不在清單裡了，這一頁變回清單。
          if (only != null) return _alone(only);
          return ApScaffold(
            title: trKey('uiSettingsHomeLedgers'),
            actions: [
              ApIconButton(
                icon: ApIcons.plus,
                label: trKey('uiLedgersCreate'),
                onPressed: _create,
              ),
            ],
            body: _all(wide),
          );
        },
      );
    },
  );

  Widget _all(bool wide) {
    final ledgers = _feed.data;
    final shown = ledgers == null || ledgers.isEmpty
        ? null
        : ledgers.where((l) => l.id == _viewing).firstOrNull ??
              ledgers.where(_active).firstOrNull ??
              ledgers.first;
    final invites = InviteArea(
      key: _inviteArea,
      token: widget.invitationToken ?? '',
      asked: widget.invited,
      onLinkDone: () => widget.onInvitationClosed?.call(),
      onOpen: _enter,
    );
    final list = [
      if (ledgers == null && _feed.error != null)
        PlanFailed(error: _feed.error, onRetry: _feed.load)
      else if (ledgers == null)
        ApCard(child: ApSkeleton.rows(count: 4))
      else ...[
        if (_feed.error != null)
          PlanStale(
            error: _feed.error,
            at: _feed.savedAt,
            onRetry: _feed.loading ? null : _feed.load,
          ),
        _list(ledgers, wide ? shown : null, wide),
      ],
    ];
    if (!wide || shown == null) {
      return SettingsBody(onRefresh: _refresh, top: invites, first: list);
    }
    return _detail(
      shown,
      builder: (context, cards, reload) => SettingsBody(
        flex: const (2, 3),
        shown: shown.id,
        onRefresh: () => [_refresh(), reload()].wait,
        top: invites,
        first: list,
        second: cards,
      ),
    );
  }

  Widget _list(List<LedgerOption> ledgers, LedgerOption? shown, bool wide) {
    if (ledgers.isEmpty) {
      return ApCard(child: ApEmptyState(title: trKey('ledgerNoLedger')));
    }
    return SettingGroup(
      title: trKey('uiLedgersList'),
      hint: ledgers.length > 1 ? trKey('uiAppSettingsLedgersHint') : null,
      rows: [
        for (final ledger in ledgers)
          _LedgerRow(
            key: ValueKey('ledger-${ledger.id}'),
            ledger: ledger,
            active: _active(ledger),
            shown: ledger.id == shown?.id,
            onOpen: () => _open(ledger, wide),
            onUse: () => _use(ledger),
          ),
      ],
      foot: [
        // 還沒有共用帳本的人不一定知道右上角的＋是做什麼的。
        if (!ledgers.any((ledger) => ledger.isShared)) ...[
          Text(
            trKey('uiLedgersPersonalBody'),
            style: ApType.body.copyWith(color: context.ap.text2),
          ),
          ApButton.outline(
            label: trKey('uiLedgersCreate'),
            icon: ApIcons.plus,
            onPressed: _create,
          ),
        ],
      ],
    );
  }
}

/// 一本帳：點整列看內容，右邊的按鈕才會換過去。
class _LedgerRow extends StatelessWidget {
  const _LedgerRow({
    super.key,
    required this.ledger,
    required this.active,
    required this.shown,
    required this.onOpen,
    required this.onUse,
  });

  final LedgerOption ledger;

  /// 現在用的、平板右邊正在看的。
  final bool active, shown;
  final VoidCallback onOpen, onUse;

  @override
  Widget build(BuildContext context) {
    final use = trKey('uiAppSettingsSwitch');
    return ColoredBox(
      color: shown ? context.ap.surface2 : Colors.transparent,
      child: SettingRow(
        name: ledger.displayName,
        hint: ledger.isShared
            ? [
                trKey('uiLedgersPeople', {'count': ledger.memberCount}),
                ledgerRoleName(ledger.role),
              ].join('・')
            : trKey('uiLedgersOnlyYou'),
        value: active ? trKey('uiLedgersActive') : null,
        accent: true,
        onTap: onOpen,
        trailing: active
            ? null
            : Semantics(
                label: trKey('uiAppSettingsSwitchTo', {
                  'name': ledger.displayName,
                }),
                button: true,
                excludeSemantics: true,
                onTap: onUse,
                child: ApButton.outline(label: use, onPressed: onUse),
              ),
      ),
    );
  }
}
