import test from 'node:test';
import assert from 'node:assert/strict';
import { inviteToken, memberName, tellAudit } from '../../components/features/ledgers/manage/model.ts';

test('邀請碼要是 64 個十六進位字，被信箱切斷的算壞掉', () => {
  assert.deepEqual(inviteToken('A'.repeat(64)), { token: 'a'.repeat(64), broken: false });
  assert.deepEqual(inviteToken('a'.repeat(40)), { token: '', broken: true });
  assert.deepEqual(inviteToken(''), { token: '', broken: false });
});

test('沒有寫名字的成員用信箱稱呼', () => {
  assert.equal(memberName({ displayName: '', email: 'a@example.com' }), 'a@example.com');
  assert.equal(memberName({ displayName: '小華', email: 'a@example.com' }), '小華');
});

const tell = (action: string, resourceType = 'member', metadata?: string) => tellAudit({ action, resourceType, resourceId: 'u2', metadata });

test('成員的操作紀錄說得出對象與權限', () => {
  assert.deepEqual(tell('member.invited', 'member', '{"email":"a@example.com","role":"editor"}'), { key: 'invited', email: 'a@example.com', role: 'editor' });
  assert.deepEqual(tell('member.role_changed', 'member', '{"role":"viewer"}'), { key: 'roleChanged', member: 'u2', role: 'viewer' });
  assert.deepEqual(tell('ledger.ownership_transferred', 'ledger'), { key: 'handed', member: 'u2' });
  assert.deepEqual(tell('ledger.renamed', 'ledgers', '{"name":"我們家","previousName":"家"}'), { key: 'renamed', name: '我們家' });
  assert.deepEqual(tell('invitation.declined', 'invitations', '{"email":"a@example.com","role":"viewer"}'), { key: 'declined' });
  assert.equal(tell('member.removed', 'member', '不是 JSON').member, 'u2');
  assert.equal(tell('member.invited', 'member', 'null').key, 'invited');
});

test('記帳的操作從請求方法與資料種類換成白話', () => {
  assert.deepEqual(tell('POST /api/transactions', 'transactions'), { key: 'add', what: 'transactions' });
  assert.deepEqual(tell('PATCH /api/accounts/1', 'accounts'), { key: 'edit', what: 'accounts' });
  assert.deepEqual(tell('DELETE /api/stock-dividends/1', 'stock-dividends'), { key: 'delete', what: 'stocks' });
  assert.deepEqual(tell('MCP add_transaction', 'transactions'), { key: 'tool', what: 'transactions' });
  assert.deepEqual(tell('POST /api/something', 'something'), { key: 'add', what: 'other' });
});
