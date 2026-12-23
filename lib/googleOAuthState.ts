import crypto from 'crypto';
import { registerTtlMapPrune } from './memoryStorePrune';

const GOOGLE_OAUTH_STATE_TTL_MS = 10 * 60 * 1000;

type GoogleOAuthStateEntry = {
  issuedAt: number;
  // This binds the state to the
  // browser/client that requested it, closing OAuth login-CSRF where an
  // attacker relays their own code+state into a victim's browser
  // (AUTHZ-VULN-06).
  bindingToken: string;
  // 有值時只能用來綁定，而且要由同一個人的同一次登入送出。綁定用的 state 若能互換，
  // 受害者會被誘導綁定攻擊者的 Google 帳號，攻擊者之後就能登入受害者的帳號。
  // fresh 表示發出時已經確認過是本人，在 Google 的視窗停留超過五分鐘也能完成綁定。
  link?: { userId: string; sessionId: string; fresh: boolean };
};

const googleOAuthStates = new Map<string, GoogleOAuthStateEntry>();
registerTtlMapPrune(
  googleOAuthStates,
  (entry) => (Date.now() - entry.issuedAt) > GOOGLE_OAUTH_STATE_TTL_MS,
);

function pruneGoogleOAuthStates() {
  const now = Date.now();
  for (const [state, entry] of googleOAuthStates.entries()) {
    if ((now - entry.issuedAt) > GOOGLE_OAUTH_STATE_TTL_MS) googleOAuthStates.delete(state);
  }
}

export function issueGoogleOAuthState(link?: GoogleOAuthStateEntry['link']): { state: string; bindingToken: string } {
  pruneGoogleOAuthStates();
  const state = crypto.randomBytes(24).toString('base64url');
  const bindingToken = crypto.randomBytes(24).toString('hex');
  googleOAuthStates.set(state, { issuedAt: Date.now(), bindingToken, link });
  return { state, bindingToken };
}

export function consumeGoogleOAuthStateEntry(state: unknown): Omit<GoogleOAuthStateEntry, 'issuedAt'> | null {
  if (typeof state !== 'string' || state.length < 20 || state.length > 200) return null;
  pruneGoogleOAuthStates();
  const entry = googleOAuthStates.get(state);
  if (!entry) return null;
  googleOAuthStates.delete(state);
  if ((Date.now() - entry.issuedAt) > GOOGLE_OAUTH_STATE_TTL_MS) return null;
  return { bindingToken: entry.bindingToken, link: entry.link };
}
