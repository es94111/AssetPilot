import crypto from 'crypto';
import { server as webauthnServer } from '@passwordless-id/webauthn';

/** In-memory challenge store (per process) */
export interface PasskeyChallengeEntry {
  challenge: string;
  userId: string | null;
  expiresAt: number;
  /** 用途限定（例如 'recovery'）；一般登入／註冊 challenge 不帶此欄位 */
  purpose?: string;
  /** 綁定的外部 id（例如復原工作階段 id） */
  bindingId?: string;
  /** 發出時已經確認過是本人，用它登記 Passkey 不必再驗證，中途超過五分鐘也能完成。 */
  fresh?: boolean;
}

export const passkeyChallenge = new Map<string, PasskeyChallengeEntry>();

export function issuePasskeyChallenge(
  userId?: string | null,
  options: { purpose?: string; bindingId?: string; fresh?: boolean } = {},
): { key: string; challenge: string } {
  const challenge = webauthnServer.randomChallenge();
  const key = crypto.randomUUID();
  passkeyChallenge.set(key, {
    challenge,
    userId: userId || null,
    expiresAt: Date.now() + 5 * 60 * 1000,
    ...(options.purpose ? { purpose: options.purpose } : {}),
    ...(options.bindingId ? { bindingId: options.bindingId } : {}),
    ...(options.fresh ? { fresh: true } : {}),
  });
  for (const [k, v] of passkeyChallenge) {
    if (v.expiresAt < Date.now()) passkeyChallenge.delete(k);
  }
  return { key, challenge };
}

export function consumePasskeyChallenge(key: string): PasskeyChallengeEntry | null {
  const entry = passkeyChallenge.get(key);
  if (!entry) return null;
  passkeyChallenge.delete(key);
  if (entry.expiresAt < Date.now()) return null;
  return entry;
}
