// 過渡期只交接明確列出的自動工作。手動操作和寫入事件仍由原路由處理。
type BackgroundJob =
  | 'recurring' | 'invoice-match' | 'stock-recurring' | 'stock-price'
  | 'webhook' | 'push' | 'audit-prune' | 'reports' | 'restic' | 'keyring';

export function nodeRunsJob(job: BackgroundJob): boolean {
  const delegated = process.env.ASSETPILOT_GO_JOBS;
  return !delegated || !delegated.split(',').some((name) => name.trim() === job);
}
