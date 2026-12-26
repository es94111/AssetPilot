import 'dart:async';

import 'package:flutter/semantics.dart' show OrdinalSortKey;
import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../ledger_pages.dart';
import '../offline/home_cache.dart';
import '../offline/offline_draft_core.dart' show isSameLedger;
import '../ui/ui.dart';
import 'home/home_sheets.dart' show showHomeLedgers;
import 'ledger_screen.dart' show LedgerOption, LedgerScreen;

/// 目前知道的帳本，來自最近一次讀到的清單。還沒讀到時是空的。
List<LedgerOption> knownLedgerOptions() => [
  for (final row in ApiClient.instance.ledgerRows.value.whereType<Map>())
    LedgerOption.fromJson(row.cast<String, dynamic>()),
];

/// [ledgerId] 的名稱。共用帳本的名稱還沒讀到時是 null。
String? ledgerNameOf(String ledgerId) {
  if (ledgerId.isEmpty || ledgerId.startsWith('personal:')) {
    return trKey('ledgerPersonal');
  }
  for (final ledger in knownLedgerOptions()) {
    if (ledger.id == ledgerId) return ledger.displayName;
  }
  return null;
}

/// 有沒有第二本帳。只有一本的人不用看到帳本名稱。
bool hasOtherLedgers() =>
    !ApiClient.instance.isPersonalLedger ||
    ApiClient.instance.ledgerRows.value.length > 1;

/// 選另一本帳。各頁都聽 `activeLedgerChanges`，不用再通知；[onChanged] 是另外要做的事。
Future<void> openLedgerSwitcher(
  BuildContext context, {
  VoidCallback? onChanged,
}) {
  final api = ApiClient.instance;
  final navigator = Navigator.of(context);
  return showHomeLedgers(
    context,
    activeId: api.activeLedgerId,
    load: () async => [
      for (final row in (await api.ledgers()).whereType<Map>())
        LedgerOption.fromJson(row.cast<String, dynamic>()),
    ],
    onSelect: (ledger) async {
      await api.setActiveLedgerId(ledger.id, readOnly: ledger.readOnly);
      onChanged?.call();
    },
    onManage: () => unawaited(
      navigator.push<void>(
        MaterialPageRoute(
          builder: (_) => LedgerScreen(onLedgerChanged: onChanged),
        ),
      ),
    ),
  );
}

/// 帳本名稱。名稱變了、換了帳本都會自己更新；共用帳本的名稱還不知道時會去問。
class LedgerName extends StatefulWidget {
  const LedgerName({super.key, this.ledgerId, required this.builder});

  /// 沒給就是目前選的那一本。
  final String? ledgerId;

  /// 只有一本帳時，name 是 null。
  final Widget Function(BuildContext context, String? name) builder;

  @override
  State<LedgerName> createState() => _LedgerNameState();
}

class _LedgerNameState extends State<LedgerName> {
  final _api = ApiClient.instance;
  late final _changes = Listenable.merge([
    _api.activeLedgerChanges,
    _api.ledgerRows,
  ]);

  /// 連不上時，用上次留在手機裡的名稱。
  ({String id, String name})? _saved;
  String? _asked;
  static Future<List<dynamic>>? _asking;

  String get _id => widget.ledgerId ?? _api.activeLedgerId;

  @override
  void initState() {
    super.initState();
    _changes.addListener(_update);
    unawaited(_ask());
  }

  @override
  void dispose() {
    _changes.removeListener(_update);
    super.dispose();
  }

  void _update() {
    if (!mounted) return;
    setState(() {});
    unawaited(_ask());
  }

  Future<void> _ask() async {
    final id = _id;
    if (_asked == id || ledgerNameOf(id) != null) return;
    _asked = id;
    try {
      // 幾個分頁同時在問時，只送一次。
      await (_asking ??= _api.ledgers().whenComplete(() => _asking = null));
    } catch (_) {
      final saved = await HomeCache.read(id);
      if (!mounted || saved == null || saved.ledger.isEmpty) return;
      setState(() => _saved = (id: id, name: saved.ledger));
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = _id;
    if (!hasOtherLedgers()) return widget.builder(context, null);
    return widget.builder(
      context,
      ledgerNameOf(id) ??
          (_saved?.id == id ? _saved!.name : trKey('uiAppLedgerShared')),
    );
  }
}

/// 「記到家裡」：表單會存到哪一本帳。
///
/// 寫了這個的頁面會存回打開時的那本，所以點通知換帳本時留著（[KeepOpen]）。
class LedgerNote extends StatelessWidget {
  const LedgerNote(this.ledgerId, {super.key});

  final String ledgerId;

  @override
  Widget build(BuildContext context) => KeepOpen(
    child: LedgerName(
      ledgerId: ledgerId,
      builder: (context, name) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
        child: Text(
          key: const ValueKey('add-ledger'),
          trKey('uiAppAddToLedger', {
            'name': name ?? trKey('uiAppLedgerShared'),
          }),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: ApType.sub.copyWith(
            color: context.ap.text2,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}

/// 表單開著時 App 換到別本帳，才寫出它會存到哪一本。和 [LedgerNote] 一樣會留著，
/// 不要放在會捲出畫面的清單裡。
class OtherLedgerNote extends StatelessWidget {
  const OtherLedgerNote(this.ledgerId, {super.key});

  final String ledgerId;

  @override
  Widget build(BuildContext context) => KeepOpen(
    child: ValueListenableBuilder<String>(
      valueListenable: ApiClient.instance.activeLedgerChanges,
      builder: (context, active, _) => isSameLedger(ledgerId, active)
          ? const SizedBox.shrink()
          : LedgerNote(ledgerId),
    ),
  );
}

/// 頁面標題，上面一行小字是帳本名稱，按下去可以換。只有一本帳時只有標題。
class LedgerTitle extends StatelessWidget {
  const LedgerTitle({super.key, required this.child, this.canSwitch = true});

  final Widget child;

  /// 正在多選，或這一頁的條件屬於這本帳時，只寫名稱。
  final bool canSwitch;

  @override
  Widget build(BuildContext context) => LedgerName(
    builder: (context, name) {
      if (name == null) return child;
      final p = context.ap;
      final line = MediaQuery.withClampedTextScaling(
        // 頂欄放得下的程度，標題本身照樣放大。
        maxScaleFactor: 1.5,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ApType.sub.copyWith(
                  color: p.text2,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (canSwitch) ...[
              const SizedBox(width: 2),
              Icon(ApIcons.chevronDown, size: 16, color: p.text2),
            ],
          ],
        ),
      );
      void open() => unawaited(openLedgerSwitcher(context));
      final block = Stack(
        children: [
          // 報讀的範圍和手指按得到的一樣大，不是只有那行小字。
          Positioned.fill(
            child: Semantics(
              container: true,
              button: canSwitch,
              sortKey: const OrdinalSortKey(0),
              label: trKey('uiAppLedgerNow', {'name': name}),
              hint: canSwitch ? trKey('ledgerSwitchTitle') : null,
              onTap: canSwitch ? open : null,
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: ApLayout.touch),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(child: line),
                Semantics(sortKey: const OrdinalSortKey(1), child: child),
              ],
            ),
          ),
        ],
      );
      if (!canSwitch) return block;
      return Material(
        type: MaterialType.transparency,
        // 名稱和標題合起來一塊都能按，手指才按得準。
        child: InkWell(
          onTap: open,
          excludeFromSemantics: true,
          borderRadius: BorderRadius.circular(ApCorner.control),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: block,
          ),
        ),
      );
    },
  );
}

/// 規劃、行事曆、報表這些頁面的標題。從別頁打開時只寫是哪一本帳，
/// 固定在導覽上時和其他分頁一樣可以換。
class LedgerPageTitle extends StatelessWidget {
  const LedgerPageTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final pushed = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    return LedgerTitle(
      canSwitch: !pushed,
      child: Semantics(
        header: true,
        namesRoute: true,
        child: Text(
          title,
          style: (pushed ? ApType.section : ApType.title).copyWith(
            color: context.ap.text,
          ),
        ),
      ),
    );
  }
}
