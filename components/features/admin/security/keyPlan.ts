import { PURPOSES, type KeyStatus, type Purpose, type Rotation } from '../data';

/** 輪替的四步：備好新金鑰、每個副本都讀得到、舊資料重新加密、完成。 */
export const STEPS = ['made', 'checked', 'reencrypt', 'finish'] as const;

/** 停在第幾步。伺服器的狀態：prepared 等副本回報，running 重新加密中，paused 停下來了。 */
export function stepOf(rotation: Pick<Rotation, 'status' | 'scanned' | 'reencrypted'>, ready: boolean): number {
  if (rotation.status === 'prepared') return 1;
  // 還沒通過檢查就停下來的，沒有開始處理資料。
  if (rotation.status === 'paused' && !ready && !rotation.scanned && !rotation.reencrypted) return 1;
  return 2;
}

export interface KeyDraft { instances?: string; backup?: boolean; plans?: Partial<Record<Purpose, { enabled?: boolean; days?: string }>> }
export interface KeyForm { instances: string; backup: boolean; plans: Record<Purpose, { enabled: boolean; days: string }> }

/** 目前的設定加上還沒存的修改。 */
export function keyForm(status: KeyStatus, draft: KeyDraft): KeyForm {
  const plan = (purpose: Purpose) => {
    const saved = status.schedules.find((item) => item.purpose === purpose), mine = draft.plans?.[purpose];
    return { enabled: mine?.enabled ?? saved?.enabled ?? false, days: mine?.days ?? String(saved?.intervalDays || (purpose === 'jwt' ? 90 : 365)) };
  };
  return {
    instances: draft.instances ?? String(status.expectedInstanceCount || 1), backup: draft.backup ?? false,
    plans: { jwt: plan('jwt'), 'api-token': plan('api-token'), photo: plan('photo') },
  };
}

const whole = (text: string, max: number) => /^\d+$/.test(text.trim()) && Number(text) >= 1 && Number(text) <= max;
export const wrongInstances = (form: KeyForm) => !whole(form.instances, 100);
export const wrongDays = (form: KeyForm, purpose: Purpose) => !whole(form.plans[purpose].days, 3650);
/** 要打開自動輪替，卻從來沒有確認過備份。伺服器也會拒絕。 */
export const needsBackup = (form: KeyForm, status: KeyStatus) => !form.backup && !status.backupConfirmedAt && PURPOSES.some((purpose) => form.plans[purpose].enabled);
/** 這次新打開的用途，存之前要再確認一次。 */
export const newlyOn = (form: KeyForm, status: KeyStatus) => PURPOSES.filter((purpose) => form.plans[purpose].enabled && !status.schedules.find((item) => item.purpose === purpose)?.enabled);

export const keyBody = (form: KeyForm) => ({
  expectedInstanceCount: Number(form.instances), backupConfirmed: form.backup,
  schedules: PURPOSES.map((purpose) => ({ purpose, enabled: form.plans[purpose].enabled, intervalDays: Number(form.plans[purpose].days) })),
});
