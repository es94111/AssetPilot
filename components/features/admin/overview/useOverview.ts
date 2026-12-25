'use client';

import { useCallback, useMemo } from 'react';
import { useHomeData, type Loaded } from '@/components/features/home/useHomeData';
import type { ResticBackupStatus } from '@/lib/resticBackupPolicy';
import {
  API, type AuditPage, type Certs, type EmailProviders, type KeyStatus, type Login, type MegaStatus, type NotificationAi, type PhotoStorage, type PushKey, type Schedule,
  type ServerTime, type Settings, type User,
} from '../data';
import type { Snapshot } from './attention';

/** 首頁每一格各自讀取，一格失敗不影響其他格。目錄上的提醒點也用這一份。 */
export function useOverview(canWrite: boolean) {
  const settings = useHomeData<Settings>(API.settings), users = useHomeData<User[]>(API.users), email = useHomeData<EmailProviders>(API.email), push = useHomeData<PushKey>(API.push);
  const time = useHomeData<ServerTime>(API.time), schedules = useHomeData<Schedule[]>(API.schedules), logins = useHomeData<{ logs: Login[] }>(API.logins), keys = useHomeData<KeyStatus>(API.keys);
  const certs = useHomeData<Certs>(API.certs), mega = useHomeData<MegaStatus>(API.mega), lastBackup = useHomeData<AuditPage>(API.lastBackup), ai = useHomeData<NotificationAi>(API.ai);
  const photos = useHomeData<PhotoStorage>(API.photos), retention = useHomeData<{ retention_days: string }>(API.retention);
  // 一般管理員讀這一支會被拒絕，不要送出。
  const restic = useHomeData<ResticBackupStatus>(canWrite ? API.restic : null);

  const snapshot = useMemo<Snapshot>(() => ({
    settings: settings.data, email: email.data, push: push.data, schedules: schedules.data, logins: logins.data?.logs ?? null, keys: keys.data,
    certs: certs.data, mega: mega.data, restic: restic.data, lastBackup: lastBackup.data,
    // 伺服器回答的那一刻，大約在送出和收到的中間。
    time: time.data && { ...time.data, clockGap: Math.round(time.data.realNow - (time.started + time.at) / 2), slack: Math.ceil((time.at - time.started) / 2) },
  }), [settings.data, email.data, push.data, schedules.data, logins.data, keys.data, certs.data, mega.data, restic.data, lastBackup.data, time.data, time.at, time.started]);

  const checks: Loaded<unknown>[] = [settings, email, push, time, schedules, logins, keys, certs, mega, lastBackup, ...(canWrite ? [restic] : [])];
  const all = [settings, users, email, push, time, schedules, logins, keys, certs, mega, lastBackup, ai, photos, retention, restic];
  const reload = useCallback(() => { for (const one of all) one.reload(); }, all.map((one) => one.reload)); // eslint-disable-line react-hooks/exhaustive-deps
  return {
    settings, users, email, push, ai, photos, retention, snapshot, reload,
    /** 最近一次讀到內容的時間，判斷「過去一天」「多久沒備份」用，畫面不會每秒重算。 */
    now: Math.max(...checks.map((one) => one.at), 0) || Date.now(),
    waiting: checks.some((one) => one.data === null && !one.error),
    refreshing: checks.some((one) => one.loading),
    failed: checks.filter((one) => !!one.error).length,
    offline: checks.find((one) => !!one.error)?.error,
  };
}
export type OverviewData = ReturnType<typeof useOverview>;
