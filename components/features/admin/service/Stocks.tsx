'use client';

import { RefreshCw } from 'lucide-react';
import { useState, type FormEvent } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field } from '@/components/ui/Field';
import type { SectionProps } from '../AdminClient';
import { send } from '../api';
import { useJobs } from '../jobs';
import { Check, Failure, Loaded, Note, Panel, SaveBar, Values } from '../parts';
import { useAdminTime } from '../time';
import { useSettings } from '../useSettings';
import { summaryBody } from './summary';

interface Result { status: string; reason?: string; updatedSymbols?: number; totalSymbols?: number; updatedRows?: number; failed?: number }

/** 股價自動更新的開關與間隔，以及現在就更新一次。 */
export function StocksSection({ canWrite }: SectionProps) {
  const { t } = useT();
  const { when } = useAdminTime();
  const jobs = useJobs(), job = jobs.of('stocks');
  const { saved, draft, dirty, busy, failure, set, reset, save } = useSettings<{ on: boolean; minutes: string }>((now, before) => ({
    stockAutoUpdateEnabled: now.on ?? before.stockAutoUpdateEnabled, stockAutoUpdateIntervalMin: now.minutes === undefined ? before.stockAutoUpdateIntervalMin : Number(now.minutes),
  }));
  const [checked, setChecked] = useState(false);
  const wrong = draft.minutes !== undefined && !(/^\d+$/.test(draft.minutes.trim()) && Number(draft.minutes) >= 1 && Number(draft.minutes) <= 1440);
  const submit = (event: FormEvent) => { event.preventDefault(); setChecked(true); if (!wrong && !busy) void save(); };

  const updateNow = () => jobs.start('stocks', async () => {
    try {
      const result: Result = await send('POST', '/api/admin/stock-price-update/run-now', {}, 0);
      if (result.status === 'already_running') return { tone: 'warn', text: t('ui.admin.stocks.running') };
      if (result.status !== 'completed') return { tone: 'bad', text: result.reason || t('ui.admin.stocks.failed') };
      const total = result.totalSymbols ?? result.updatedSymbols ?? 0;
      if (!total) return { tone: 'good', text: t('ui.admin.stocks.nothing') };
      return { tone: result.failed ? 'warn' : 'good', text: t(result.failed ? 'ui.admin.stocks.partly' : 'ui.admin.stocks.done', { updated: result.updatedSymbols ?? 0, total, rows: result.updatedRows ?? 0, failed: result.failed ?? 0 }) };
    } finally {
      saved.reload();
    }
  });

  return (
    <>
      <Panel title={t('ui.admin.stocks.title')} hint={t('ui.admin.stocks.hint')}>
        <Loaded from={saved}>
          {(settings) => (canWrite ? (
            <form onSubmit={submit} noValidate aria-busy={busy} className="grid gap-4">
              <Check label={t('ui.admin.stocks.on')} hint={t('ui.admin.stocks.onHint')} checked={draft.on ?? settings.stockAutoUpdateEnabled} disabled={busy} onChange={(on) => set({ on })} />
              <Field
                className="max-w-64" label={t('ui.admin.stocks.every')} hint={t('ui.admin.stocks.everyHint')} inputMode="numeric" autoComplete="off" suffix={t('ui.admin.stocks.minutes')} disabled={busy}
                value={draft.minutes ?? String(settings.stockAutoUpdateIntervalMin)} onChange={(event) => set({ minutes: event.target.value })} error={checked && wrong ? t('ui.admin.stocks.wrong') : undefined}
              />
              <Failure failure={failure} />
              <SaveBar dirty={dirty} busy={busy} onReset={reset} />
            </form>
          ) : (
            <Values items={[{ label: t('ui.admin.stocks.on'), value: t(settings.stockAutoUpdateEnabled ? 'ui.admin.on' : 'ui.admin.off') }, { label: t('ui.admin.stocks.every'), value: t('ui.admin.value.stocks', { minutes: settings.stockAutoUpdateIntervalMin }) }]} />
          ))}
        </Loaded>
      </Panel>
      <Panel title={t('ui.admin.stocks.last')} hint={canWrite ? t('ui.admin.stocks.nowHint') : undefined}>
        <Loaded from={saved} lines={2}>
          {({ stockAutoUpdateLastRun: at, stockAutoUpdateLastSummary: summary }) => (
            <Values items={[{ label: t('ui.admin.stocks.lastAt'), value: at ? when(at) : t('ui.admin.stocks.never') }, !!summary && { label: t('ui.admin.stocks.lastResult'), value: summaryBody(summary) }]} />
          )}
        </Loaded>
        {canWrite && (
          <div className="flex flex-wrap items-center gap-3">
            <Button type="button" variant="outline" loading={job.running} onClick={updateNow}><RefreshCw aria-hidden="true" strokeWidth={1.75} />{t('ui.admin.stocks.now')}</Button>
            {job.running && <span role="status" className="type-sub text-text2">{t('ui.admin.stocks.working')}</span>}
          </div>
        )}
        {job.text && <Note tone={job.tone} role={job.tone === 'bad' ? 'alert' : 'status'}>{job.text}</Note>}
      </Panel>
    </>
  );
}
