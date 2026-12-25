'use client';

import { useEffect, useState, type FormEvent } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Field, SelectField } from '@/components/ui/Field';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { apiFetch, apiPost, apiPut } from '@/lib/clientApi';
import { RESTIC_BACKUP_INTERVALS, type ResticBackupSettings, type ResticBackupStatus } from '@/lib/resticBackupPolicy';
import { Note } from '../Note';
import { isUnsure } from '../reply';

const endpoint = '/api/database/restic';
const taipeiTime = new Intl.DateTimeFormat('zh-TW', {
  dateStyle: 'short', timeStyle: 'short', timeZone: 'Asia/Taipei', hourCycle: 'h23',
});

/** Restic 定期備份的狀態與條件，只有超級管理員看得到。每十秒更新一次。 */
export function ResticPanel() {
  const { t } = useT();
  const [state, setState] = useState<ResticBackupStatus | null>(null);
  const [draft, setDraft] = useState<ResticBackupSettings | null>(null);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState('');
  const [error, setError] = useState('');
  const [loadFailed, setLoadFailed] = useState(false);

  useEffect(() => {
    if (busy) return;
    const controller = new AbortController();
    let checking = false;
    async function refresh() {
      if (checking) return;
      checking = true;
      try {
        const status: ResticBackupStatus = await apiFetch(endpoint, { cache: 'no-store', signal: controller.signal });
        if (controller.signal.aborted) return;
        setState(status);
        setDraft(current => current ?? status.settings);
        setLoadFailed(false);
      } catch {
        if (!controller.signal.aborted) setLoadFailed(true);
      } finally {
        checking = false;
      }
    }
    void refresh();
    const timer = setInterval(refresh, 10_000);
    return () => { controller.abort(); clearInterval(timer); };
  }, [busy]);

  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!draft || busy) return;
    setBusy(true);
    setNotice('');
    setError('');
    try {
      const status: ResticBackupStatus = await apiPut(endpoint, draft);
      setState(status);
      setDraft(status.settings);
      setNotice(t('features.dataTransfer.restic.saved'));
    } catch (cause) {
      if (isUnsure(cause)) {
        // 讀一次伺服器現在的條件：和表單相同就是存好了。
        const now: ResticBackupStatus | null = await apiFetch(endpoint, { cache: 'no-store' }).catch(() => null);
        if (now) setState(now);
        const same = !!now && (Object.keys(draft) as (keyof ResticBackupSettings)[]).every((key) => now.settings[key] === draft[key]);
        if (same) setNotice(t('features.dataTransfer.restic.saved'));
        else setError(t(now ? 'ui.transfer.restic.notSaved' : 'ui.transfer.restic.saveUnsure'));
      } else setError(cause instanceof Error ? cause.message : t('features.dataTransfer.restic.requestFailed'));
    } finally { setBusy(false); }
  }

  async function start() {
    if (busy) return;
    setBusy(true);
    setNotice('');
    setError('');
    try {
      await apiPost(endpoint);
      setNotice(t('features.dataTransfer.restic.enqueued'));
    } catch (cause) {
      setError(isUnsure(cause) ? t('ui.transfer.restic.startUnsure') : cause instanceof Error ? cause.message : t('features.dataTransfer.restic.requestFailed'));
    } finally { setBusy(false); }
  }

  const last = state?.lastRun;
  const lastSuccess = state?.lastSuccess;
  const working = last?.status === 'queued' || last?.status === 'running';
  const failureKey = last?.errorCode ? `features.dataTransfer.restic.errors.${last.errorCode}` : '';
  const translatedFailure = failureKey ? t(failureKey) : '';
  const date = (value: number | null | undefined) => value ? taipeiTime.format(value) : t('features.dataTransfer.restic.none');

  const phase = last?.status === 'running' ? 'ui.transfer.restic.running' : 'ui.transfer.restic.queued';
  return (
    <Card aria-labelledby="restic-backup-title" className="grid grid-cols-1 gap-4">
      <div>
        <h2 id="restic-backup-title" className="type-section">{t('features.dataTransfer.restic.title')}</h2>
        <p className="type-body mt-1 text-text2">{t('ui.transfer.restic.hint')}</p>
      </div>
      {loadFailed && <Note tone="bad" role="alert">{t(state ? 'ui.transfer.restic.stale' : 'ui.transfer.restic.loadFailed')}</Note>}
      {!state && !loadFailed && <Loading className="grid grid-cols-1 gap-2"><Skeleton className="h-5 w-48" /><Skeleton className="h-5 w-64" /></Loading>}
      {state && (
        <>
          {!state.configured && <Note>{t('ui.transfer.restic.notReady')}</Note>}
          <dl className="tr-facts" aria-live="polite">
            <div><dt>{t('features.dataTransfer.restic.lastResult')}</dt><dd>{last ? t(`features.dataTransfer.restic.status.${last.status}`) : t('ui.transfer.restic.never')}</dd></div>
            <div><dt>{t('features.dataTransfer.restic.lastSuccess')}</dt><dd>{date(lastSuccess?.finishedAt)} {lastSuccess?.snapshotId && <code title={lastSuccess.snapshotId}>{lastSuccess.snapshotId.slice(0, 12)}</code>}</dd></div>
            <div><dt>{t('features.dataTransfer.restic.nextRun')}</dt><dd>{date(state.nextRunAt)}</dd></div>
          </dl>
          {working && <p role="status" className="type-body text-text2">{t(phase)}</p>}
          {failureKey && <Note tone="bad" role="alert">{translatedFailure === failureKey ? t('features.dataTransfer.restic.requestFailed') : translatedFailure}</Note>}
          {lastSuccess && lastSuccess.knownGaps > 0 && <Note tone="warn">{t('features.dataTransfer.restic.knownGaps', { count: lastSuccess.knownGaps })}</Note>}
          {last?.maintenanceError && <Note tone="warn">{t('features.dataTransfer.restic.maintenanceFailed')}</Note>}
          {draft && (
            <form onSubmit={save} className="grid grid-cols-1 gap-4 border-t border-line pt-4" aria-busy={busy}>
              <label className="tr-check">
                <input type="checkbox" checked={draft.enabled} disabled={busy || (!state.configured && !draft.enabled)} onChange={(event) => setDraft({ ...draft, enabled: event.target.checked })} />
                {t('features.dataTransfer.restic.enabled')}
              </label>
              <div className="tr-fields">
                <SelectField label={t('features.dataTransfer.restic.interval')} value={draft.intervalHours} disabled={busy} options={RESTIC_BACKUP_INTERVALS.map((value) => ({ value, label: t('features.dataTransfer.restic.hours', { count: value }) }))} onChange={(event) => setDraft({ ...draft, intervalHours: Number(event.target.value) as ResticBackupSettings['intervalHours'] })} />
                <Field type="number" inputMode="numeric" min={1} max={3650} required label={t('features.dataTransfer.restic.retention')} value={Number.isNaN(draft.retentionDays) ? '' : draft.retentionDays} disabled={busy} onChange={(event) => setDraft({ ...draft, retentionDays: event.target.valueAsNumber })} />
                <Field type="number" inputMode="numeric" min={8} max={10000} required label={t('features.dataTransfer.restic.minimum')} hint={t('ui.transfer.restic.minimumHint')} value={Number.isNaN(draft.minimumSnapshots) ? '' : draft.minimumSnapshots} disabled={busy} onChange={(event) => setDraft({ ...draft, minimumSnapshots: event.target.valueAsNumber })} />
              </div>
              <div className="flex flex-wrap gap-2 max-tablet:*:w-full">
                <Button type="submit" variant="outline" disabled={busy}>{t('features.dataTransfer.restic.save')}</Button>
                <Button type="button" variant="ghost" disabled={busy || working || !state.configured} onClick={start}>{t('features.dataTransfer.restic.start')}</Button>
              </div>
            </form>
          )}
        </>
      )}
      {notice && <Note tone="good" role="status">{notice}</Note>}
      {error && <Note tone="bad" role="alert">{error}</Note>}
    </Card>
  );
}
