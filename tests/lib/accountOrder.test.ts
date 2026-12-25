// tests/lib/accountOrder.test.ts — 記一筆選帳戶的順序，和手機 App 用同一份例子
import assert from 'node:assert/strict';
import test from 'node:test';
import { countAccountUses, orderAccounts, type AccountUseRow } from '@/lib/accountOrder';
import list from '@/shared/design/account-order-cases.json';

interface Case { name: string; today: string; accounts: { id: string; category: string }[]; rows: AccountUseRow[]; order: string[] }
const cases = list as Case[];

for (const { name, today, accounts, rows, order } of cases) {
  test(name, () => {
    const before = accounts.map(({ id }) => id);
    assert.deepEqual(orderAccounts(accounts, countAccountUses(rows, today)).map(({ id }) => id), order);
    assert.deepEqual(accounts.map(({ id }) => id), before, '不能改到傳進來的清單');
  });
}
