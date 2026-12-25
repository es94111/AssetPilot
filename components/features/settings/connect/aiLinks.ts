/** 一個連得到這裡的 AI 工具：在 ChatGPT、Claude 按同意的（oauth），或自己貼憑證的（pat）。 */
export interface AiLink {
  key: string;
  kind: 'oauth' | 'pat';
  id: string;
  name: string;
  readTools?: string[];
  allowCreate: boolean;
  allowUpdateNote: boolean;
  since: string;
  lastUsedAt: string | null;
  expiresAt: string | null;
}

export interface Connection { readTools?: string[]; expiresAt?: string | null; clientId: string; clientName: string; allowCreate: boolean; allowUpdateNote: boolean; firstConnectedAt: string; lastUsedAt: string }
export interface Credential { readTools?: string[]; id: string; name: string; status: string; allowCreate: boolean; allowUpdateNote: boolean; createdAt: string; lastUsedAt: string | null; expiresAt: string | null }

export const CONNECTIONS_URL = '/api/user/mcp-oauth-connections';
export const CREDENTIALS_URL = '/api/user/mcp-credentials';

/** clientId 可能是一個網址，要先編碼才能放進路徑。 */
export const linkUrl = ({ kind, id }: Pick<AiLink, 'kind' | 'id'>) => `${kind === 'oauth' ? CONNECTIONS_URL : CREDENTIALS_URL}/${encodeURIComponent(id)}`;

/** 兩種合成一張清單，最近用過的在前面。已撤銷、已到期的憑證不算連著。 */
export function aiLinks(connections: readonly Connection[], credentials: readonly Credential[]): AiLink[] {
  const used = (link: AiLink) => Date.parse(link.lastUsedAt ?? link.since) || 0;
  return [
    ...connections.map(({ clientId, clientName, firstConnectedAt, ...rest }): AiLink => ({ ...rest, key: `oauth:${clientId}`, kind: 'oauth', id: clientId, name: clientName || clientId, since: firstConnectedAt, expiresAt: rest.expiresAt ?? null })),
    ...credentials.filter(({ status }) => status === 'active').map(({ id, name, readTools, allowCreate, allowUpdateNote, createdAt, lastUsedAt, expiresAt }): AiLink => ({ key: `pat:${id}`, kind: 'pat', id, name, readTools, allowCreate, allowUpdateNote, since: createdAt, lastUsedAt, expiresAt })),
  ].sort((a, b) => used(b) - used(a));
}
