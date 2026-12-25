// 記一筆選帳戶的順序，和網頁用 ../shared/design/account-order-cases.json 同一份例子；
// 帳戶頁的順序用 account-kind-cases.json。
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/account_order.dart';
import 'package:assetpilot/models.dart';
import 'package:assetpilot/screens/accounts/account_arrangement.dart';
import 'package:assetpilot/screens/accounts/account_rules.dart';
import 'package:flutter_test/flutter_test.dart';

dynamic _read(String name) =>
    jsonDecode(File('../shared/design/$name').readAsStringSync());

List<Account> _accounts(Object? rows) => [
  for (final row in rows as List)
    Account.fromJson({
      ...row as Map<String, dynamic>,
      'created_at': row['createdAt'],
    }),
];

void main() {
  for (final c in (_read('account-order-cases.json') as List).cast<Map>()) {
    test('記一筆選帳戶：${c['name']}', () {
      final rows = [
        for (final row in c['rows'] as List)
          Txn.fromJson(row as Map<String, dynamic>),
      ];
      final uses = countAccountUses(rows, DateTime.parse(c['today'] as String));
      expect([
        for (final a in orderAccounts(_accounts(c['accounts']), uses)) a.id,
      ], c['order']);
    });
  }

  final kinds = _read('account-kind-cases.json') as Map<String, dynamic>;
  for (final c in (kinds['order'] as List).cast<Map>()) {
    test('帳戶頁：${c['name']}', () {
      final groups = groupAccounts(
        _accounts(c['accounts']),
        AccountArrangement(ids: (c['arranged'] as List).cast<String>()),
      );
      expect([
        for (final rows in groups.values) ...rows.map((a) => a.id),
      ], c['expected']);
    });
  }
}
