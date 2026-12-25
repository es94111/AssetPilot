export type Freq = 'daily' | 'weekly' | 'monthly';

/** 來自 GET /api/user/report-schedules。enabled 是「打開而且用信件寄」。 */
export interface ReportSchedule {
  id: string; ledgerId: string; freq: Freq; hour: number; minute: number; weekday: number; dayOfMonth: number; enabled: boolean; lastRun: number; lastSummary: string;
}

type Translate = (key: string, vars?: Record<string, string | number>) => string;
const two = (value: number) => String(value).padStart(2, '0');

/** 星期幾，0 是週日。清單從週一開始。 */
export const WEEKDAYS = [1, 2, 3, 4, 5, 6, 0];
export const weekdayName = (t: Translate, day: number) => t('ui.app.weekdays').split(',')[(day + 6) % 7];
export const clock = ({ hour, minute }: Pick<ReportSchedule, 'hour' | 'minute'>) => `${two(hour)}:${two(minute)}`;

/** 什麼時候寄：每月 1 日 09:00。 */
export function describe(t: Translate, schedule: ReportSchedule): string {
  const tn = (key: string, vars: Record<string, string | number>) => t(`ui.settings.notify.${key}`, vars);
  const time = clock(schedule);
  if (schedule.freq === 'daily') return tn('eachDay', { time });
  if (schedule.freq === 'weekly') return tn('eachWeek', { day: weekdayName(t, schedule.weekday), time });
  return schedule.dayOfMonth === 0 ? tn('eachMonthEnd', { time }) : tn('eachMonth', { day: schedule.dayOfMonth, time });
}

/** 上一次的結果。summary 是伺服器給管理員看的紀錄，這裡換成一般人看得懂的說法。 */
export function lastResult({ lastRun, lastSummary }: Pick<ReportSchedule, 'lastRun' | 'lastSummary'>): 'never' | 'sent' | 'sending' | 'mailNoService' | 'mailNoAddress' | 'mailNoLedger' | 'mailViewer' | 'mailFailed' {
  const text = lastSummary ?? '';
  if (!text) return lastRun ? 'sent' : 'never';
  if (/Email 成功|本月份已寄送過/.test(text)) return 'sent';
  if (text.endsWith('：寄送中')) return 'sending';
  if (text.includes('寄信服務未設定')) return 'mailNoService';
  if (text.includes('Email 格式錯誤')) return 'mailNoAddress';
  if (text.includes('已失去此帳本權限')) return 'mailNoLedger';
  return text.includes('唯讀') ? 'mailViewer' : 'mailFailed';
}
