// cmd/testkit 的測試用：以 tests/e2e/support/testUser.ts 執行同樣的步驟，或用 Node 驗證登入狀態。
// 只由 Go 測試啟動，資料庫是該測試專用的拋棄式測試庫。
import { text } from 'node:stream/consumers';

if (!/\/ap_[0-9a-f]{32}_test(\?|$)/.test(process.env.DATABASE_URL ?? '')) throw new Error('Expected a disposable test database');
const { initDB, getDB } = await import('../../lib/db.ts');
const kit = await import('../../tests/e2e/support/testUser.ts');
const steps = JSON.parse(await text(process.stdin));
await initDB();
try {
  const out = [];
  const actions = {
    init: () => null,
    user: (options) => kit.createE2ETestUser(options),
    stock: ({ user, ...options }) => kit.createE2EStock(user, options),
    category: ({ user, type, name, parentId }) =>
      (type === 'income' ? kit.createE2EIncomeCategory : kit.createE2EExpenseCategory)(user, name, parentId),
    transaction: ({ user, ...options }) => kit.createE2ETransaction(user, options),
    cleanup: ({ user }) => kit.deleteE2ETestUser(user),
    async verify({ token }) {
      const { verifyToken } = await import('../../lib/auth.ts');
      const { verifyLoginSession } = await import('../../lib/sessionHelpers.ts');
      const claims = verifyToken(token);
      return { ...claims, session: verifyLoginSession(claims.userId, claims.sessionId, token) };
    },
  };
  // 後面的步驟用 "$0" 取用第 0 步的 ID。
  const id = (value) => typeof value === 'string' && /^\$\d+$/.test(value)
    ? out[Number(value.slice(1))].id ?? out[Number(value.slice(1))] : value;
  for (const { action, ...options } of steps) {
    out.push(await actions[action](Object.fromEntries(Object.entries(options).map(([k, v]) => [k, id(v)]))) ?? null);
  }
  console.log('RESULT ' + JSON.stringify(out));
} finally {
  getDB().close();
}
