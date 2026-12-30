export type Role = 'owner' | 'editor' | 'viewer';
export interface Ledger { id: string; name: string; isShared: boolean; isPersonal: boolean; role: Role; memberCount: number }
export interface Member { id: string; email: string; displayName: string; role: Role; joinedAt: number }
/** 我寄出的邀請。過期和被拒絕的留 30 天。只有這三種狀態，看不到對方有沒有帳號、看過了沒有。 */
export interface Invitation { id: string; email: string; role: 'editor' | 'viewer'; expiresAt: number; status: 'pending' | 'expired' | 'declined' }
export interface AuditEntry { id: string; actorUserId: string; actorEmail: string; action: string; resourceType: string; resourceId: string; result: string; metadata?: string; createdAt: number }

export const ledgerUrl = (id: string, rest = '') => `/api/ledgers/${encodeURIComponent(id)}${rest}`;
export const memberName = (member: Pick<Member, 'displayName' | 'email'>) => member.displayName || member.email;

/** 網址裡的邀請碼。格式不對的（例如信箱軟體切斷了網址）和過期的一樣，都不能用。 */
export function inviteToken(value: string): { token: string; broken: boolean } {
  const ok = /^[a-f0-9]{64}$/i.test(value);
  return { token: ok ? value.toLowerCase() : '', broken: Boolean(value) && !ok };
}

const WHAT: Record<string, string> = { transactions: 'transactions', accounts: 'accounts', 'repayment-plans': 'accounts', categories: 'categories', tags: 'tags', budgets: 'budgets', goals: 'goals', recurring: 'recurring' };
const what = (type: string) => WHAT[type] ?? (type.startsWith('stock') ? 'stocks' : 'other');

interface Told { key: string; name?: string; what?: string; role?: Role; email?: string; member?: string }

/** 操作紀錄存的是程式用的代號，換成「誰做了什麼」要用的譯文鍵與內容。 */
export function tellAudit({ action, resourceType, resourceId, metadata }: Pick<AuditEntry, 'action' | 'resourceType' | 'resourceId' | 'metadata'>): Told {
  let extra: { email?: unknown; role?: unknown; name?: unknown } = {};
  try { extra = JSON.parse(metadata || '{}') ?? {}; } catch { /* 舊的紀錄沒有內容 */ }
  const role = extra.role === 'owner' || extra.role === 'editor' || extra.role === 'viewer' ? extra.role : undefined;
  const email = typeof extra.email === 'string' ? extra.email : undefined;
  switch (action) {
    case 'ledger.created': return { key: 'created' };
    case 'ledger.renamed': return { key: 'renamed', name: typeof extra.name === 'string' ? extra.name : '' };
    case 'member.invited': return { key: 'invited', email: email ?? '', role: role ?? 'viewer' };
    case 'member.role_changed': return { key: 'roleChanged', member: resourceId, role: role ?? 'viewer' };
    case 'member.removed': return { key: 'removed', member: resourceId, email };
    case 'member.left': return { key: 'left' };
    case 'ledger.ownership_transferred': return { key: 'handed', member: resourceId };
    case 'invitation.revoked': return { key: 'revoked' };
    case 'invitation.accepted': return { key: 'accepted' };
    case 'invitation.declined': return { key: 'declined' };
    case 'recurring.generated': return { key: 'recurring' };
    case 'stock_recurring.generated': return { key: 'stockRecurring' };
  }
  if (action.startsWith('MCP ')) return { key: 'tool', what: what(resourceType) };
  const method = action.split(' ')[0];
  return { key: method === 'POST' ? 'add' : method === 'DELETE' ? 'delete' : 'edit', what: what(resourceType) };
}
