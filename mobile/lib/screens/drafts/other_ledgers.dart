import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../offline/draft_groups.dart';
import '../../ui/ui.dart';
import '../transactions/tx_refs.dart';
import 'draft_cards.dart';
import 'draft_info.dart';

/// 帳本的名稱。帳本不在了、以前也沒記下來時，只能說是別的共用帳本。
String draftPlaceName(DraftGroup group) => group.personal
    ? trKey('ledgerPersonal')
    : group.name.isEmpty
    ? trKey('uiAppDraftSomeLedger')
    : group.name;

/// 哪一本有幾筆，例如「個人帳本 2 筆、我們家（已經不在） 1 筆」。
String draftPlaces(Iterable<DraftGroup> groups) => [
  for (final group in groups)
    if (group.outstanding > 0)
      trKey('uiAppDraftPlaceCount', {
        'name': group.gone
            ? trKey('uiAppDraftPlaceGone', {'name': draftPlaceName(group)})
            : draftPlaceName(group),
        'count': group.outstanding,
      }),
].join('、');

/// 好幾筆一共多少錢，收入、支出、轉帳和不同的幣別分開寫。
String draftTotals(Iterable<DraftInfo> infos) {
  final sums = <(String, String), num>{};
  for (final info in infos) {
    if (info.amount case final amount?) {
      final key = (info.kind, info.currency);
      sums[key] = (sums[key] ?? 0) + amount;
    }
  }
  return [
    for (final MapEntry(key: (kind, currency), value: sum) in sums.entries)
      '$kind ${amountsHidden.value ? hiddenAmount : formatMoney(sum, currency: currency, symbol: true)}',
  ].join('、');
}

/// 別本帳本的草稿。先說這本怎麼了，再列出每一筆。
class OtherLedgerDrafts extends StatelessWidget {
  const OtherLedgerDrafts({
    super.key,
    required this.group,
    required this.refs,
    required this.busy,
    required this.onSwitch,
    required this.onMoveAll,
    required this.onDeleteAll,
    required this.onOpen,
  });

  final DraftGroup group;
  final TxRefs refs;
  final bool busy;
  final VoidCallback onSwitch;
  final VoidCallback onMoveAll;
  final VoidCallback onDeleteAll;
  final ValueChanged<DraftInfo> onOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final movable = group.drafts.any((d) => d.postedTransactionId == null);
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    trKey('uiAppDraftPlace', {
                      'name': draftPlaceName(group),
                      'count': group.drafts.length,
                    }),
                    style: ApType.section,
                  ),
                ),
                Text(
                  trKey(
                    group.gone
                        ? 'uiAppDraftGoneHint'
                        : group.unsure
                        ? 'uiAppDraftUnsureHint'
                        : group.readOnly
                        ? 'uiAppDraftElsewhereViewer'
                        : 'uiAppDraftElsewhereHint',
                  ),
                  style: ApType.body.copyWith(
                    color: group.gone ? p.warn : p.text2,
                  ),
                ),
              ],
            ),
          ),
          ApCard.rows(
            rows: [
              for (final draft in group.drafts)
                if (DraftInfo(draft, refs) case final info)
                  DraftRow(
                    key: ValueKey(draft.clientRef),
                    info: info,
                    sending: false,
                    onTap: busy ? null : () => onOpen(info),
                  ),
            ],
          ),
          const SizedBox(height: 8),
          if (group.gone)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                ApButton.danger(
                  label: trKey('uiAppDraftDeleteAll'),
                  onPressed: busy ? null : onDeleteAll,
                ),
                if (movable)
                  ApButton.outline(
                    label: trKey('uiAppDraftMoveAll'),
                    onPressed: busy ? null : onMoveAll,
                  ),
              ],
            )
          else if (!group.unsure)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: ApButton.outline(
                label: trKey('uiAppDraftSwitch'),
                icon: ApIcons.arrowLeftRight,
                onPressed: busy ? null : onSwitch,
              ),
            ),
        ],
      ),
    );
  }
}
