import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../accounts/account_saver.dart' show readFailure;
import '../ledger_title.dart' show knownLedgerOptions;
import 'connection_sheet.dart';
import 'invoice_list.dart';
import 'invoice_view.dart';
import 'invoices_store.dart';
import 'sync_card.dart';

/// 發票：從發票存摺拿回來的發票，一張一張確認是哪一筆支出。
class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({super.key});

  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  final _api = ApiClient.instance;

  /// 共用帳本沒有發票，是 null。
  InvoicesStore? _store;

  /// 手機上蓋在清單上面的明細。
  ApPageRoute<void>? _page;

  @override
  void initState() {
    super.initState();
    _begin();
    _api.activeLedgerChanges.addListener(_switched);
  }

  @override
  void dispose() {
    _api.activeLedgerChanges.removeListener(_switched);
    _end(leaving: true);
    super.dispose();
  }

  void _begin() => _store = _api.isPersonalLedger ? InvoicesStore() : null;

  /// 明細還在關的時候仍然會用到舊的資料，等它關完再收掉。
  void _end({bool leaving = false}) {
    final (store, page) = (_store, _page);
    if (store == null) return;
    _page = null;
    if (page == null) return store.dispose();
    unawaited(page.completed.whenComplete(store.dispose));
    void close() {
      if (page.isActive) page.navigator?.removeRoute(page);
    }

    // 整頁正在收掉時不能動其他頁面，等這一格畫完。
    leaving
        ? WidgetsBinding.instance.addPostFrameCallback((_) => close())
        : close();
  }

  void _switched() {
    if (_api.activeLedgerId == _store?.ledgerId) return;
    _end();
    setState(_begin);
  }

  /// 手機：選了一張就蓋上明細。明細自己會在沒有要看的發票時關掉。
  void _cover(InvoicesStore store) {
    if (!mounted || _page != null || store.openId == null) return;
    final page = ApPageRoute<void>(builder: (_) => _InvoicePage(store));
    _page = page;
    unawaited(
      Navigator.of(context, rootNavigator: true).push(page).whenComplete(() {
        if (_page != page) return;
        _page = null;
        if (store.openId != null) store.open(null);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    if (store == null) return const _PersonalOnly();
    return ApScaffold(
      title: trKey('featuresInvoicesTitle'),
      actions: [
        const ApHideAmountsButton(),
        ApIconButton(
          icon: ApIcons.settings2,
          label: trKey('uiInvoicesSettingsOpen'),
          onPressed: () => openInvoiceSettings(context, store),
        ),
      ],
      body: ListenableBuilder(
        key: ObjectKey(store),
        listenable: Listenable.merge([store, amountsHidden]),
        builder: (context, _) =>
            _Panes(store: store, covered: _page != null, onCover: _cover),
      ),
    );
  }
}

/// 清單與明細。寬的時候並排；手機把明細蓋上去，見 [onCover]。
class _Panes extends StatefulWidget {
  const _Panes({
    required this.store,
    required this.covered,
    required this.onCover,
  });

  final InvoicesStore store;

  /// 明細已經用整頁打開。這時轉成橫的也不搬動，填到一半的內容才不會不見。
  final bool covered;
  final ValueChanged<InvoicesStore> onCover;

  @override
  State<_Panes> createState() => _PanesState();
}

class _PanesState extends State<_Panes> {
  static const _twoColumns = 700.0;

  /// 明細放在旁邊。打開之後才變窄時留在原地，改成蓋住清單。
  bool _beside = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final store = widget.store;
      final id = store.openId;
      final wide = box.maxWidth >= _twoColumns;
      _beside = id != null && !widget.covered && (_beside || wide);
      if (id != null && !_beside && !widget.covered) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => widget.onCover(store),
        );
      }
      final split = _beside && wide;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Offstage(
            offstage: _beside && !wide,
            child: SizedBox(
              width: split
                  ? (box.maxWidth * .5).clamp(360.0, 480.0)
                  : box.maxWidth,
              child: _Overview(store),
            ),
          ),
          if (id != null && _beside) ...[
            if (wide) VerticalDivider(width: 1, color: context.ap.line),
            Expanded(
              child: ApSwap(
                id: id,
                child: InvoiceView(
                  key: ValueKey(id),
                  store: store,
                  id: id,
                  onClose: () => store.open(null),
                ),
              ),
            ),
          ],
        ],
      );
    },
  );
}

/// 手機上的明細。處理完一張就換下一張，沒有下一張時自己關掉。
class _InvoicePage extends StatefulWidget {
  const _InvoicePage(this.store);

  final InvoicesStore store;

  @override
  State<_InvoicePage> createState() => _InvoicePageState();
}

class _InvoicePageState extends State<_InvoicePage> {
  /// 正在關的時候還要看得到最後那一張。
  late String _id = widget.store.openId!;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_follow);
  }

  @override
  void dispose() {
    widget.store.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    final next = widget.store.openId;
    if (next == _id) return;
    if (next == null) return apClose(context);
    setState(() => _id = next);
  }

  @override
  Widget build(BuildContext context) =>
      InvoiceView(key: ValueKey(_id), store: widget.store, id: _id);
}

/// 還有幾張要確認、更新發票、清單。
class _Overview extends StatelessWidget {
  const _Overview(this.store);

  final InvoicesStore store;

  @override
  Widget build(BuildContext context) {
    final unlinked = store.unlinked;
    if (unlinked.data == null && unlinked.error != null) {
      return ApErrorState(
        message: readFailure(unlinked.error),
        onRetry: store.refresh,
      );
    }
    final settings = store.settings;
    final connected =
        settings != null && settings.connected && settings.configured;
    final nothing = store.counts?.total == 0;
    return LayoutBuilder(
      builder: (context, box) {
        final side = ((box.maxWidth - ApLayout.form) / 2).clamp(
          0.0,
          double.infinity,
        );
        return ApRefresh(
          onRefresh: store.refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  side,
                  4,
                  side,
                  ApScaffold.bottomPadding(context),
                ),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _Summary(store),
                            const SizedBox(height: 16),
                            SyncCard(
                              store: store,
                              onSettings: () =>
                                  openInvoiceSettings(context, store),
                            ),
                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),
                    if (!nothing || connected) InvoiceList(store: store),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary(this.store);

  final InvoicesStore store;

  @override
  Widget build(BuildContext context) {
    final counts = store.counts;
    if (counts == null) {
      return const ApSkeleton(
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: ApBone(width: 200, height: 28),
        ),
      );
    }
    final skipped = counts.unlinked - counts.pending;
    final first = store.todoIds.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            counts.pending > 0
                ? trKey('uiShellTodoInvoices', {'count': counts.pending})
                : trKey(
                    counts.total == 0 ? 'uiInvoicesNone' : 'uiInvoicesAllDone',
                  ),
            style: ApType.title,
          ),
        ),
        if (skipped > 0)
          Text(
            trKey('uiInvoicesSkippedOf', {'count': skipped}),
            style: ApType.body.copyWith(color: context.ap.text2),
          ),
        if (first != null && store.openId == null) ...[
          const SizedBox(height: 12),
          ApButton(
            label: trKey('uiInvoicesStart'),
            onPressed: () => store
              ..show(InvoiceTab.todo, search: '', period: '')
              ..open(first),
          ),
        ],
      ],
    );
  }
}

/// 共用帳本：發票是個人的，要先換回自己的帳本。
class _PersonalOnly extends StatefulWidget {
  const _PersonalOnly();

  @override
  State<_PersonalOnly> createState() => _PersonalOnlyState();
}

class _PersonalOnlyState extends State<_PersonalOnly> {
  final _api = ApiClient.instance;
  bool _busy = false;

  Future<void> _switch() async {
    setState(() => _busy = true);
    try {
      if (_api.ledgerRows.value.isEmpty) await _api.ledgers();
      final personal = knownLedgerOptions()
          .where((ledger) => ledger.isPersonal)
          .firstOrNull;
      if (personal != null) await _api.setActiveLedgerId(personal.id);
    } catch (error) {
      if (mounted) {
        apToast(context, readFailure(error), kind: ApToastKind.error);
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('featuresInvoicesTitle'),
    body: SingleChildScrollView(
      child: ApEmptyState(
        title: trKey('uiInvoicesSharedTitle'),
        message: trKey('uiInvoicesSharedHint'),
        action: ApButton(
          label: trKey('uiInvoicesSharedSwitch'),
          busy: _busy,
          onPressed: _switch,
        ),
      ),
    ),
  );
}
