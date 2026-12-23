// 股票交易匯入時，重複交易的判斷。Node 與 Go 共用同一份案例。
import assert from 'node:assert/strict';
import { int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const { createTradeDuplicateCheck } = await lib('stockTradeImport');
const ids = Array.from({ length: 6 }, (_, i) => String(i).repeat(32));
save('import-duplicates', series(3000, () => {
  const content = () => pick(['甲', '甲', '乙', '丙']);
  const existing = ids.filter(() => rnd() < 0.4).map((id) => ({ id, hash: content() }));
  const rows = series(int(1, 8), () => ({ id: rnd() < 0.35 ? '' : pick(ids), hash: content() }));
  const fileIds = rows.map((row) => row.id).filter(Boolean);
  // 檔案裡的識別碼，有些屬於自己的交易，有些是別的使用者的。
  const taken = fileIds.filter((id) => existing.some((trade) => trade.id === id) || Number(id[0]) % 3 === 1);
  // 依序匯入兩次。第二次匯入同一份檔案不能再寫入。
  const run = (before, used) => {
    const check = createTradeDuplicateCheck(before, fileIds, used);
    return rows.map((row) => {
      if (check.isDuplicate(row.id, row.hash)) return null;
      return check.accept(row.id, row.hash);
    });
  };
  const first = run(existing, taken);
  const after = [...existing, ...rows.flatMap((row, i) => (first[i] === null ? [] : [{ id: first[i] || 'new-' + i, hash: row.hash }]))];
  const again = run(after, [...taken, ...first.filter(Boolean)]);
  assert(again.every((id) => id === null), '重複匯入同一份檔案寫入了新的交易');
  return { existing, rows, taken, out: first };
}));
