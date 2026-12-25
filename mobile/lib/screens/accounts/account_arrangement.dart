import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../generated/account_kinds.dart';
import '../../models.dart';
import '../../offline/offline_draft_core.dart' show isPersonalLedgerId;
import 'account_rules.dart';

/// 每一組裡面怎麼排：自己排（沒有排過就是依種類）、餘額、名稱。
enum AccountSort { manual, balance, name }

/// 帳戶怎麼排，選項和規則與網頁相同。每本帳本分開記，存在這台裝置。
class AccountArrangement {
  const AccountArrangement({
    this.sort = AccountSort.manual,
    this.ids = const [],
  });

  final AccountSort sort;

  /// 自己排過的順序，帳戶的識別碼。
  final List<String> ids;

  static String _keyOf(String ledgerId) =>
      'assetpilot.accounts-order.v1.'
      '${isPersonalLedgerId(ledgerId) ? 'personal' : ledgerId}';

  static Future<AccountArrangement> load(String ledgerId) async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(
        _keyOf(ledgerId),
      );
      if (saved == null) return const AccountArrangement();
      final json = jsonDecode(saved) as Map<String, dynamic>;
      return AccountArrangement(
        sort: AccountSort.values.byName(json['sort'] as String),
        ids: (json['ids'] as List).cast<String>(),
      );
    } catch (_) {
      return const AccountArrangement(); // 讀不懂就依種類
    }
  }

  Future<void> save(String ledgerId) async {
    try {
      await (await SharedPreferences.getInstance()).setString(
        _keyOf(ledgerId),
        jsonEncode({'sort': sort.name, 'ids': ids}),
      );
    } catch (_) {
      // 記不住時，這次打開期間仍然有效。
    }
  }
}

/// 沒有排過的放在排過的後面，先照種類，再照加入的先後。同時加入的再看識別碼，
/// 每次讀取才會一樣。例子在 `shared/design/account-kind-cases.json`。
List<Account> sortAccounts(
  Iterable<Account> accounts, [
  AccountArrangement arrangement = const AccountArrangement(),
]) {
  final ids = arrangement.ids;
  final place = {for (final (at, id) in ids.indexed) id: at};
  int placeOf(Account a) => place[a.id] ?? ids.length;
  int kindOf(Account a) {
    final at = accountKinds.indexWhere((kind) => kind.id == a.category);
    return at < 0 ? accountKinds.length : at;
  }

  int added(Account a, Account b) {
    final byTime = a.createdAt.compareTo(b.createdAt);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  }

  // 信用卡是欠得多的在前面。
  num size(Account a) => a.isCard ? -a.twdAccumulated : a.twdAccumulated;
  return [...accounts]..sort((a, b) {
    final first = switch (arrangement.sort) {
      AccountSort.name => _compareNames(a.name, b.name),
      AccountSort.balance => size(b).compareTo(size(a)),
      AccountSort.manual => switch (placeOf(a).compareTo(placeOf(b))) {
        0 => kindOf(a).compareTo(kindOf(b)),
        final byPlace => byPlace,
      },
    };
    return first != 0 ? first : added(a, b);
  });
}

final _parts = RegExp(r'\d+|\D+');

/// 名稱裡的數字照大小排，「卡 2」在「卡 10」前面。
int _compareNames(String a, String b) {
  final left = _parts.allMatches(a.toLowerCase()).map((m) => m[0]!).toList();
  final right = _parts.allMatches(b.toLowerCase()).map((m) => m[0]!).toList();
  for (var i = 0; i < left.length && i < right.length; i++) {
    final (x, y) = (int.tryParse(left[i]), int.tryParse(right[i]));
    final order = x != null && y != null
        ? x.compareTo(y)
        : left[i].compareTo(right[i]);
    if (order != 0) return order;
  }
  return left.length.compareTo(right.length);
}
