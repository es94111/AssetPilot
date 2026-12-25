import 'dart:math';

import '../api_client.dart';
import 'offline_draft_core.dart';
import 'offline_draft_service.dart';
import 'offline_draft_store.dart';

/// 一本帳的草稿。
class DraftGroup {
  const DraftGroup({
    required this.ledgerId,
    required this.name,
    required this.drafts,
    this.current = false,
    this.gone = false,
    this.unsure = false,
    this.readOnly = false,
  });

  final String ledgerId;

  /// 帳本名稱，不知道時是空字串。
  final String name;
  final List<OfflineDraft> drafts;

  /// 現在用的這一本，可以直接送出。
  final bool current;

  /// 已經不在帳本清單裡：被刪掉，或這個人不再是成員。
  final bool gone;

  /// 這次登入還沒讀到帳本清單，不知道還在不在。
  final bool unsure;
  final bool readOnly;

  bool get personal => isPersonalLedgerId(ledgerId);
  int get outstanding => drafts.where(isOutstanding).length;
}

/// 不只目前這一本，這個人所有帳本的草稿。
extension DraftGroups on OfflineDraftService {
  /// 所有帳本的草稿：目前這本在最前面（沒有草稿也會有），再來是已經不在的，
  /// 其他的照名稱排。
  Future<List<DraftGroup>> groups() async {
    final here = ledgerId;
    final owner = await ownerKey();
    final all = await OfflineDraftStore.loadAll(owner);
    final names = await OfflineDraftStore.readNames(owner);
    final known = ApiClient.instance.knownLedgers.value;
    DraftGroup group(String id, List<OfflineDraft> drafts) {
      final personal = isPersonalLedgerId(id);
      final ledger = known?[id];
      return DraftGroup(
        ledgerId: id,
        name: ledger?.name ?? names[id] ?? '',
        drafts: drafts,
        current: isSameLedger(id, here),
        gone: !personal && known != null && ledger == null,
        unsure: !personal && known == null,
        readOnly: ledger?.readOnly ?? false,
      );
    }

    final others = [
      for (final MapEntry(key: id, value: drafts) in all.entries)
        if (!isSameLedger(id, here)) group(id, drafts),
    ];
    int rank(DraftGroup g) => g.gone
        ? 0
        : isPersonalLedgerId(g.ledgerId)
        ? 1
        : 2;
    others.sort((a, b) {
      final gap = rank(a) - rank(b);
      return gap != 0 ? gap : a.name.compareTo(b.name);
    });
    return [
      group(here, all[isPersonalLedgerId(here) ? '' : here] ?? const []),
      ...others,
    ];
  }

  /// 帳本已經不在了，把 [drafts] 改記到個人帳本。帳戶與分類要重新選才能送出。
  /// 只差照片的那些，交易早就記在原本的帳本，不搬。
  Future<List<OfflineDraft>> moveToPersonal(List<OfflineDraft> drafts) async {
    final owner = await ownerKey();
    final random = Random.secure();
    final moved = <OfflineDraft>[];
    final byLedger = <String, Set<String>>{};
    for (final draft in drafts) {
      if (draft.postedTransactionId != null) continue;
      (byLedger[draft.ledgerId] ??= {}).add(draft.clientRef);
    }
    for (final MapEntry(key: from, value: refs) in byLedger.entries) {
      if (isPersonalLedgerId(from)) continue;
      await OfflineDraftStore.move(
        owner,
        from: from,
        to: '',
        refs: refs,
        change: (draft) {
          final next = movedToPersonal(draft, newClientRef(random));
          moved.add(next);
          return next;
        },
      );
    }
    await refreshCount();
    return moved;
  }
}
