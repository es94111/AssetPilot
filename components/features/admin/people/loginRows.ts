import type { Login } from '../data';
import { dayIn } from '../clock';

export interface LoginFilter { email: string; from: string; to: string; failed: boolean }
export const NO_FILTER: LoginFilter = { email: '', from: '', to: '', failed: false };
export const filterCount = ({ email, from, to, failed }: LoginFilter) => [email, from || to, failed].filter(Boolean).length;

/** 日期用帳本時區的整天，和畫面上寫的日期一致。 */
export const filterLogins = (logs: readonly Login[], { email, from, to, failed }: LoginFilter, timezone: string) => logs.filter((log) => {
  if (email && (log.email ?? '') !== email) return false;
  if (failed && log.isSuccess !== false) return false;
  if (!from && !to) return true;
  const day = dayIn(timezone, log.loginAt);
  return (!from || day >= from) && (!to || day <= to);
});

/** 舊紀錄沒有識別碼，伺服器用時間代替，這種不能刪。 */
export const canDelete = (log: Login) => !!log.id && !/^(ts|rid):/.test(log.id);

/** 出現過的信箱，後面加上名稱，給篩選的選單用。 */
export function loginPeople(logs: readonly Login[]) {
  const names = new Map<string, string>();
  for (const { email, displayName } of logs) if (email && !names.get(email)) names.set(email, displayName ?? '');
  return [...names].sort(([a], [b]) => a.localeCompare(b)).map(([value, name]) => ({ value, label: name ? `${value}（${name}）` : value }));
}

/** 試算表會把 = + - @ 開頭的內容當成公式，裝置與名稱是別人能填的，所以前面加上單引號。 */
const cell = (value: unknown) => { const text = String(value ?? ''); return `"${(/^[=+\-@\t\r]/.test(text) ? `'${text}` : text).replace(/"/g, '""')}"`; };
export const loginsCsv = (logs: readonly Login[], time: (at: number) => string) => [
  'loginAt,ipAddress,country,loginMethod,device,isSuccess,email,displayName',
  ...logs.map((log) => [time(log.loginAt), log.ipAddress, log.country, log.loginMethod, log.device, log.isSuccess ? 'true' : 'false', log.email, log.displayName].map(cell).join(',')),
].join('\n');
