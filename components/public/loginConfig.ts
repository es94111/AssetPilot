import type { WebLoginConfig } from '@/types/api';
import { readReply } from '@/lib/loginProblem';

/** 登入頁的設定。自架的容器啟動時才會收到 Google 與 Turnstile 設定，所以每次開頁都要問伺服器。 */
export type LoginConfig = WebLoginConfig & {
  oauthRegistrationEnabled?: boolean;
  publicRegistration?: boolean;
  allowlistEnabled?: boolean;
};

export async function loadLoginConfig(): Promise<LoginConfig> {
  return readReply(await fetch('/api/config', { cache: 'no-store' }));
}
