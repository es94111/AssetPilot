/** 登入中的帳號資料，來自 GET /api/auth/me。 */
export interface Profile {
  id: string; email: string; displayName?: string; isAdmin?: boolean; googleLinked?: boolean; appleLinked?: boolean; defaultCurrency?: string;
}
export interface Passkey { id: string; deviceName?: string | null; createdAt?: string | null }
export interface CodeStatus { generated: boolean; remaining: number; total: number; createdAt: number | null }
export interface LoginConfig { googleClientId?: string | null; googleCodeFlow?: boolean; appleEnabled?: boolean; appleWebEnabled?: boolean }

/** 剩幾組以下就提醒換一批。 */
export const FEW_CODES = 2;

export type Safety = 'none' | 'risk' | 'noCodes' | 'low' | 'single' | 'good';

/** 網站沒有開放 Google 時，綁定了也不能登入，伺服器同樣不算。 */
export const googleOpen = (config: LoginConfig) => Boolean(config.googleCodeFlow && config.googleClientId);

export const appleOpen = (config: LoginConfig) => Boolean(config.appleEnabled || config.appleWebEnabled);

/** 真的能登入的方式有幾種：每一把 Passkey 算一種。 */
export const countMethods = (googleLinked: boolean, config: LoginConfig, passkeys: number, appleLinked = false) => (googleLinked && googleOpen(config) ? 1 : 0) + (appleLinked && appleOpen(config) ? 1 : 0) + passkeys;

/** 用一句話回答「現在安不安全」：先看進不進得來，再看救不救得回來。 */
export function judge(methods: number, codes: number): Safety {
  if (methods === 0) return 'none';
  if (codes === 0) return methods === 1 ? 'risk' : 'noCodes';
  if (codes <= FEW_CODES) return 'low';
  return methods === 1 ? 'single' : 'good';
}
