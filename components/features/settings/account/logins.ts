export interface Session { id: string; deviceName?: string; loginAt: number; ipAddress?: string; deviceId?: string; isCurrent?: boolean }
export interface Login { loginAt: number; ipAddress?: string; country?: string; loginMethod?: string; device?: string; deviceId?: string; isAdminLogin?: boolean }

/** 登入紀錄的方式：專有名詞直接顯示，其他的給譯文鍵。 */
export function methodName(method = ''): { name: string; key?: 'password' | 'recovery' } {
  const known: Record<string, string> = { google: 'Google', passkey: 'Passkey', apple: 'Apple' };
  if (method === 'password') return { name: '', key: 'password' };
  if (method.includes('recovery')) return { name: '', key: 'recovery' };
  return { name: known[method] ?? method };
}

/** 兩個字母的國家代碼換成中文。查不到、內部網路與空白的都不顯示。 */
export function countryName(code: string | undefined, locale: string): string {
  if (!/^[A-Z]{2}$/.test(code ?? '') || code === 'XX' || code === 'ZZ') return '';
  try {
    const name = new Intl.DisplayNames([locale], { type: 'region' }).of(code!) ?? '';
    return name === code ? '' : name;
  } catch { return ''; }
}
