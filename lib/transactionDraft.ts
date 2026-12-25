/**
 * 記一筆沒存就關掉時留下的內容，每位使用者一份，存在這個瀏覽器。
 * 登出或換人登入時由 clientOfflineQueue 一起清掉。
 */
const PREFIX = 'assetpilot.transactionDraft.v1.';
/** 太久以前的內容已經不記得是什麼，不再提醒。 */
const KEEP_MS = 7 * 24 * 60 * 60 * 1000;

export function readTransactionDraft<T extends { ledgerId: string; savedAt: number }>(userId: string, ledgerId: string): T | null {
  try {
    const draft = JSON.parse(window.localStorage.getItem(PREFIX + userId) ?? 'null') as T | null;
    return draft && draft.ledgerId === ledgerId && Date.now() - draft.savedAt < KEEP_MS ? draft : null;
  } catch {
    return null;
  }
}

/** 回傳有沒有真的存下來。 */
export function writeTransactionDraft(userId: string, draft: { ledgerId: string; savedAt: number }): boolean {
  try {
    window.localStorage.setItem(PREFIX + userId, JSON.stringify(draft));
    return true;
  } catch {
    return false;
  }
}

export function removeTransactionDraft(userId: string) {
  try {
    window.localStorage.removeItem(PREFIX + userId);
  } catch {
    // 瀏覽器不給用儲存空間時，本來就沒有存。
  }
}

/** 清掉所有人的內容，keepUserId 的留著。 */
export function clearTransactionDrafts(storage: Storage, keepUserId: string | null) {
  const stale: string[] = [];
  for (let index = 0; index < storage.length; index += 1) {
    const key = storage.key(index);
    if (key?.startsWith(PREFIX) && key !== PREFIX + keepUserId) stale.push(key);
  }
  for (const key of stale) storage.removeItem(key);
}
