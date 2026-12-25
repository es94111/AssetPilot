import { TRANSACTION_BATCH_LIMIT } from '@/lib/transactionEditRules';
import { isTransfer, type Category, type Tx } from './model';

export type BatchAction = 'category' | 'date' | 'addTags' | 'removeTags' | 'delete';

export type BatchPlan = {
  /** 要送給伺服器的交易。 */
  targets: Tx[];
  /** 不能這樣改，會略過的筆數。 */
  skippedTransfers: number;
  skippedFees: number;
  /** 收入不能放進支出的分類，反過來也是。 */
  skippedKind: number;
};

/**
 * 先算好會改哪些、略過哪些，畫面說的和實際做的才會一樣。
 * 轉帳沒有分類與標籤。國外刷卡手續費的分類和日期跟著原交易，伺服器不接受單獨修改。
 */
export function planBatch(selected: readonly Tx[], action: BatchAction, category?: Category | null): BatchPlan {
  const plan: BatchPlan = { targets: [], skippedTransfers: 0, skippedFees: 0, skippedKind: 0 };
  const chosen = new Set(selected.map((tx) => tx.id));
  const linked = new Set<string>();
  for (const tx of selected) {
    if (action === 'delete') {
      // 轉帳的兩筆、手續費與原交易會一起刪。兩筆都選時只送一筆，否則後面那批會找不到已經刪掉的。
      if (linked.has(tx.id)) continue;
      if (tx.linkedId && chosen.has(tx.linkedId)) linked.add(tx.linkedId);
      plan.targets.push(tx);
    } else if (isTransfer(tx) && action !== 'date') plan.skippedTransfers += 1;
    else if (tx.isFxFee && (action === 'category' || action === 'date')) plan.skippedFees += 1;
    else if (action === 'category' && category && category.type !== tx.type) plan.skippedKind += 1;
    else plan.targets.push(tx);
  }
  return plan;
}

/** 沒有選到、但會跟著一起刪掉的筆數：手續費或它的原交易。轉帳在清單上本來就是一筆，不另外算。 */
export function alsoDeleted(selected: readonly Tx[]) {
  const chosen = new Set(selected.map((tx) => tx.id));
  return new Set(selected.filter((tx) => tx.linkedId && !isTransfer(tx) && !chosen.has(tx.linkedId)).map((tx) => tx.linkedId)).size;
}

/** 清單重讀後的選取：已經不在的拿掉，內容改過的換成新的，合計才會對。都沒變就回傳原本的。 */
export function reconcile(selected: ReadonlyMap<string, Tx>, found: ReadonlyMap<string, Tx>): ReadonlyMap<string, Tx> {
  const next = new Map([...selected.keys()].flatMap((id) => { const tx = found.get(id); return tx ? [[id, tx] as const] : []; }));
  return next.size === selected.size && [...next].every(([id, tx]) => selected.get(id) === tx) ? selected : next;
}

/** 每一筆看到的版本。伺服器發現有一筆已經改過就整批不做，不會改到和畫面上不同的內容。 */
export const seenVersions = (rows: readonly Tx[]) => Object.fromEntries(rows.flatMap((tx) => (tx.updatedAt ? [[tx.id, tx.updatedAt]] : [])));

/** 伺服器一次最多 500 筆，超過時分批。 */
export function inBatches<T>(items: readonly T[], size = TRANSACTION_BATCH_LIMIT): T[][] {
  return Array.from({ length: Math.ceil(items.length / size) }, (_, index) => items.slice(index * size, (index + 1) * size));
}
