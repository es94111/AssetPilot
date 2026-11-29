import 'server-only';

import { getTurnstileSiteKey } from './turnstile';

export interface WebLoginConfig {
  googleClientId: string | null;
  googleCodeFlow: boolean;
  turnstileSiteKey: string | null;
}

export function getWebLoginConfig(): WebLoginConfig {
  const googleClientId = process.env.GOOGLE_CLIENT_ID || null;
  return {
    googleClientId,
    googleCodeFlow: Boolean(googleClientId && process.env.GOOGLE_CLIENT_SECRET),
    turnstileSiteKey: getTurnstileSiteKey() || null,
  };
}
