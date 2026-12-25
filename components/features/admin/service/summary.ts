const STAMP = /\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})/;

/**
 * 伺服器的執行摘要長這樣：`2026-12-24T05:30:00Z 排程：更新 12/12 檔（30 筆持股）（完成於 2026-12-24T05:30:04Z）`。
 * 時間另外用帳本時區寫了，這裡去掉機器用的時間，留下誰觸發的和結果。
 */
export const summaryBody = (summary: string) => summary
  .replace(new RegExp(`^${STAMP.source}\\s*`), '')
  .replace(new RegExp(`（完成於 ${STAMP.source}）`, 'g'), '')
  .trim();
