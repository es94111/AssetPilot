import { createHash } from 'node:crypto';

export function dashboardLayoutCookieName(userId: string): string {
  const accountId = userId.trim() || 'anonymous';
  const accountKey = createHash('sha256').update(accountId).digest('hex').slice(0, 24);
  return `assetpilot_dashboard_layout_v1_${accountKey}`;
}
