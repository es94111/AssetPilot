'use client';

import { useEffect, useState, type FormEvent } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { KawaiiShieldCheckIcon } from '@/components/icons/KawaiiIcons';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/Input';
import { Select } from '@/components/ui/Select';
import { apiFetch, apiPost, apiPut } from '@/lib/clientApi';
import { RESTIC_BACKUP_INTERVALS, type ResticBackupSettings, type ResticBackupStatus } from '@/lib/resticBackupPolicy';

const endpoint = '/api/database/restic';
const taipeiTime = new Intl.DateTimeFormat('zh-TW', {
  dateStyle: 'short', timeStyle: 'short', timeZone: 'Asia/Taipei', hourCycle: 'h23',
});

export default function ResticBackupPanel() {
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
      setError(cause instanceof Error ? cause.message : t('features.dataTransfer.restic.requestFailed'));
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
      setError(cause instanceof Error ? cause.message : t('features.dataTransfer.restic.requestFailed'));
    } finally { setBusy(false); }
  }

  const last = state?.lastRun;
  const lastSuccess = state?.lastSuccess;
  const working = last?.status === 'queued' || last?.status === 'running';
  const failureKey = last?.errorCode ? `features.dataTransfer.restic.errors.${last.errorCode}` : '';
  const translatedFailure = failureKey ? t(failureKey) : '';
  const date = (value: number | null | undefined) => value ? taipeiTime.format(value) : t('features.dataTransfer.restic.none');

  return (
    <section className="kawaii-sticker space-y-4 p-5" aria-labelledby="restic-backup-title">
      <h2 id="restic-backup-title" className="flex items-center gap-2 text-lg font-semibold text-[var(--text)]">
        <span className="flex size-8 shrink-0 items-center justify-center rounded-xl bg-[var(--income-bg)] text-[var(--income)]">
          <KawaiiShieldCheckIcon size={17} aria-hidden="true" />
        </span>
        {t('features.dataTransfer.restic.title')}
      </h2>
      {loadFailed && <p role="alert" className="text-sm text-[var(--danger)]">{t('features.dataTransfer.restic.loadFailed')}</p>}
      {state ? <>
        {!state.configured && <p className="text-sm text-[var(--text-secondary)]">{t('features.dataTransfer.restic.configurationNeeded')}</p>}
        <dl className="grid gap-3 rounded-xl bg-[var(--surface-subtle)] p-4 text-sm text-[var(--text)] sm:grid-cols-3" aria-live="polite">
          <div>
            <dt className="font-semibold">{t('features.dataTransfer.restic.lastResult')}</dt>
            <dd>{last ? t(`features.dataTransfer.restic.status.${last.status}`) : t('features.dataTransfer.restic.none')}</dd>
          </div>
          <div className="min-w-0">
            <dt className="font-semibold">{t('features.dataTransfer.restic.lastSuccess')}</dt>
            <dd>{date(lastSuccess?.finishedAt)} {lastSuccess?.snapshotId && <code title={lastSuccess.snapshotId}>{lastSuccess.snapshotId.slice(0, 12)}</code>}</dd>
          </div>
          <div>
            <dt className="font-semibold">{t('features.dataTransfer.restic.nextRun')}</dt>
            <dd>{date(state.nextRunAt)}</dd>
          </div>
        </dl>
        {failureKey && <p role="alert" className="text-sm text-[var(--danger)]">{translatedFailure === failureKey ? t('features.dataTransfer.restic.requestFailed') : translatedFailure}</p>}
        {lastSuccess && lastSuccess.knownGaps > 0 && <p className="text-sm">{t('features.dataTransfer.restic.knownGaps', { count: lastSuccess.knownGaps })}</p>}
        {last?.maintenanceError && <p className="text-sm">{t('features.dataTransfer.restic.maintenanceFailed')}</p>}
        {draft && <form onSubmit={save} className="space-y-3" aria-busy={busy}>
          <label className="flex w-fit items-center gap-2 text-sm font-medium">
            <input type="checkbox" checked={draft.enabled} disabled={busy || (!state.configured && !draft.enabled)}
              onChange={event => setDraft({ ...draft, enabled: event.target.checked })} />
            {t('features.dataTransfer.restic.enabled')}
          </label>
          <div className="grid gap-x-4 sm:grid-cols-3">
            <Select label={t('features.dataTransfer.restic.interval')} value={draft.intervalHours} disabled={busy}
              options={RESTIC_BACKUP_INTERVALS.map(value => ({ value, label: t('features.dataTransfer.restic.hours', { count: value }) }))}
              onChange={event => setDraft({ ...draft, intervalHours: Number(event.target.value) as ResticBackupSettings['intervalHours'] })} />
            <Input type="number" min={1} max={3650} required label={t('features.dataTransfer.restic.retention')}
              value={Number.isNaN(draft.retentionDays) ? '' : draft.retentionDays} disabled={busy}
              onChange={event => setDraft({ ...draft, retentionDays: event.target.valueAsNumber })} />
            <Input type="number" min={8} max={10000} required label={t('features.dataTransfer.restic.minimum')}
              value={Number.isNaN(draft.minimumSnapshots) ? '' : draft.minimumSnapshots} disabled={busy}
              onChange={event => setDraft({ ...draft, minimumSnapshots: event.target.valueAsNumber })} />
          </div>
          <div className="flex flex-wrap gap-2">
            <Button type="submit" disabled={busy}>{t('features.dataTransfer.restic.save')}</Button>
            <Button type="button" variant="outline" disabled={busy || working || !state.configured} onClick={start}>
              {t('features.dataTransfer.restic.start')}
            </Button>
          </div>
        </form>}
      </> : !loadFailed && <p role="status" className="text-sm text-[var(--text-secondary)]">{t('features.dataTransfer.restic.loading')}</p>}
      {notice && <p role="status" className="text-sm text-[var(--text-secondary)]">{notice}</p>}
      {error && <p role="alert" className="text-sm text-[var(--danger)]">{error}</p>}
    </section>
  );
}
