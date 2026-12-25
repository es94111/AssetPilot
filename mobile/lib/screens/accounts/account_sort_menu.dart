import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'account_arrangement.dart';
import 'account_rules.dart';
import 'accounts_store.dart';

String _sortName(AccountArrangement now, AccountSort sort) =>
    trKey(switch (sort) {
      AccountSort.manual when now.ids.isEmpty => 'uiAccountsSortAdded',
      AccountSort.manual => 'uiAccountsSortManual',
      AccountSort.balance => 'uiAccountsSortBalance',
      AccountSort.name => 'uiAccountsSortName',
    });

/// 每一組裡面怎麼排，選項和網頁相同。按鈕上寫著現在的順序。
class AccountSortButton extends StatelessWidget {
  const AccountSortButton({super.key, required this.store});

  final AccountsStore store;

  @override
  Widget build(BuildContext context) {
    final name = _sortName(store.arrangement, store.arrangement.sort);
    return Semantics(
      button: true,
      label: trKey('uiAccountsSortLabel', {'name': name}),
      excludeSemantics: true,
      onTap: () => _choose(context),
      child: ApButton.text(
        key: const ValueKey('accounts-sort'),
        label: name,
        icon: ApIcons.arrowDownWideNarrow,
        onPressed: () => _choose(context),
      ),
    );
  }

  Future<void> _choose(BuildContext context) async {
    final now = store.arrangement;
    final arrange = await apShowSheet<bool>(
      context,
      title: trKey('uiAccountsSortTitle'),
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final sort in AccountSort.values)
            Semantics(
              selected: sort == now.sort,
              child: ApRow(
                title: _sortName(now, sort),
                trailing: SizedBox.square(
                  dimension: 22,
                  child: sort == now.sort
                      ? Icon(
                          ApIcons.check,
                          size: 22,
                          color: context.ap.accentText,
                        )
                      : null,
                ),
                onTap: () {
                  store.arrange(AccountArrangement(sort: sort, ids: now.ids));
                  Navigator.pop(context, false);
                },
              ),
            ),
          Divider(height: 1, color: context.ap.line),
          ApRow(
            title: trKey('uiAccountsSortArrange'),
            chevron: true,
            onTap: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (arrange != true || !context.mounted) return;
    await apShowSheet<void>(
      context,
      title: trKey('uiAccountsSortArrange'),
      builder: (_) => _Arrange(store: store),
    );
  }
}

/// 自己排：只在同一組裡移動，用按鈕，報讀軟體也能用。每動一次就存。
class _Arrange extends StatelessWidget {
  const _Arrange({required this.store});

  final AccountsStore store;

  /// 從現在看到的順序開始排，選「餘額」再來調整時不會整個跳掉。
  void _move(List<List<Account>> groups, int group, int from, int to) {
    final lists = [
      for (final rows in groups) [for (final account in rows) account.id],
    ];
    lists[group].insert(to, lists[group].removeAt(from));
    store.arrange(AccountArrangement(ids: [for (final list in lists) ...list]));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final p = context.ap;
      final all = groupAccounts(store.accounts ?? const [], store.arrangement);
      final groups = all.values.toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              trKey('uiAccountsSortDevice'),
              style: ApType.body.copyWith(color: p.text2),
            ),
          ),
          for (final (at, name) in all.keys.indexed) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Semantics(
                header: true,
                child: Text(
                  accountGroupName(name),
                  style: ApType.body.copyWith(
                    color: p.text2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            for (final (index, account) in groups[at].indexed)
              _ArrangeRow(
                key: ValueKey('arrange-${account.id}'),
                name: account.name,
                first: index == 0,
                last: index == groups[at].length - 1,
                onMove: (to) => _move(groups, at, index, switch (to) {
                  _Move.top => 0,
                  _Move.up => index - 1,
                  _Move.down => index + 1,
                }),
              ),
          ],
          const SizedBox(height: 8),
        ],
      );
    },
  );
}

enum _Move { top, up, down }

class _ArrangeRow extends StatelessWidget {
  const _ArrangeRow({
    super.key,
    required this.name,
    required this.first,
    required this.last,
    required this.onMove,
  });

  final String name;
  final bool first, last;
  final ValueChanged<_Move> onMove;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 16, right: 4),
    child: Row(
      children: [
        Expanded(child: Text(name, style: ApType.row)),
        ApIconButton(
          icon: ApIcons.arrowUpToLine,
          label: trKey('uiAccountsSortTop', {'name': name}),
          onPressed: first ? null : () => onMove(_Move.top),
        ),
        ApIconButton(
          icon: ApIcons.arrowUp,
          label: trKey('uiAccountsSortUp', {'name': name}),
          onPressed: first ? null : () => onMove(_Move.up),
        ),
        ApIconButton(
          icon: ApIcons.arrowDown,
          label: trKey('uiAccountsSortDown', {'name': name}),
          onPressed: last ? null : () => onMove(_Move.down),
        ),
      ],
    ),
  );
}
