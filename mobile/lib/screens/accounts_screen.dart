import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../models.dart';
import '../ui/ui.dart';
import 'accounts/account_actions.dart';
import 'accounts/account_detail.dart';
import 'accounts/accounts_list.dart';
import 'accounts/accounts_store.dart';

/// 帳戶：總資產與每個帳戶的餘額。寬度夠時左邊是清單、右邊是明細。
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen>
    with WidgetsBindingObserver {
  /// 內容寬度到這裡才分兩欄，和交易頁相同。
  static const _splitWidth = 700.0;

  final _store = AccountsStore();
  Account? _current;
  bool _split = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ApiClient.instance.activeLedgerChanges.addListener(_onLedger);
    unawaited(_store.load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ApiClient.instance.activeLedgerChanges.removeListener(_onLedger);
    _store.dispose();
    super.dispose();
  }

  /// 換了帳本，右邊正在看的是另一本的帳戶。
  void _onLedger() => setState(() => _current = null);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _store.catchUp();
  }

  void _open(Account account) {
    if (_split) {
      setState(() => _current = account);
      return;
    }
    // 蓋住底部導覽，明細的按鈕才放得下。
    Navigator.of(context, rootNavigator: true).push<void>(
      ApPageRoute(
        builder: (_) => AccountDetailView(store: _store, account: account),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: ApiClient.instance.activeLedgerReadOnlyChanges,
    builder: (context, readOnly, _) => ListenableBuilder(
      listenable: Listenable.merge([_store, amountsHidden]),
      builder: (context, _) => _page(context, readOnly),
    ),
  );

  Widget _page(BuildContext context, bool readOnly) => ApScaffold(
    titleWidget: AccountsTitle(readOnly: readOnly),
    actions: [
      const ApHideAmountsButton(),
      if (!readOnly)
        ApIconButton(
          icon: ApIcons.plus,
          label: trKey('uiAppAccAdd'),
          onPressed: _store.accounts == null
              ? null
              : () => openAccountForm(context, _store),
        ),
    ],
    body: LayoutBuilder(
      builder: (context, box) {
        final split = box.maxWidth >= _splitWidth;
        _split = split;
        final list = AccountsList(
          store: _store,
          readOnly: readOnly,
          current: split ? _current?.id : null,
          onRefresh: _store.load,
          onOpen: _open,
        );
        if (!split) return list;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: (box.maxWidth * .5).clamp(360, 480), child: list),
            VerticalDivider(width: 1, color: context.ap.line),
            Expanded(
              child: ApSwap(id: _current?.id, child: _pane(context)),
            ),
          ],
        );
      },
    ),
  );

  Widget _pane(BuildContext context) {
    final current = _current;
    if (current == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            trKey('uiAppAccPickOne'),
            textAlign: TextAlign.center,
            style: ApType.body.copyWith(color: context.ap.text3),
          ),
        ),
      );
    }
    return AccountDetailView(
      key: ValueKey(current.id),
      store: _store,
      account: current,
      onClose: () => setState(() => _current = null),
      onOpen: _open,
    );
  }
}
