'use client';

import { RefreshCw } from 'lucide-react';
import { useState } from 'react';
import { Button } from '@/components/ui/button';
import { SelectField } from '@/components/ui/Field';
import { ApiResponseError, isUncertain, notifyDataChanged } from '@/lib/clientApi';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { write } from '../accounts/save';
import { Note } from '../data-transfer/Note';
import type { ConnectionSettings } from './ConnectionSheet';
import { recentPeriods } from './model';
import { isRefused, useWords } from './useWords';

type Outcome = { tone: 'good' | 'warn' | 'bad' | 'info'; title: string; text?: string };

/** 向發票存摺拿新發票。伺服器一次拿一期，拿的期間離開也會做完。 */
export function SyncBar({ settings, today, onSettings, onSynced }: {
  settings: { data: ConnectionSettings | null; error: unknown; loading: boolean; reload: () => void }; today: string; onSettings: () => void; onSynced: () => void;
}) {
  const { t, periodName, reason } = useWords();
  const { activeId } = useActiveLedger();
  const periods = today ? recentPeriods(today, 12) : [];
  const [chosen, setChosen] = useState('');
  const [busy, setBusy] = useState(false);
  const [outcome, setOutcome] = useState<Outcome | null>(null);
  const period = chosen || periods[0] || '';

  async function sync() {
    setBusy(true);
    setOutcome(null);
    const name = periodName(period);
    try {
      const { imported, matched } = await write<{ imported: number; matched: number }>('POST', '/api/invoices/sync', { period }, activeId, (reply) => Number.isInteger(reply?.imported));
      setOutcome({
        tone: 'good', title: t(imported ? 'ui.invoices.sync.done' : 'ui.invoices.sync.nothing', { period: name, count: imported }),
        text: matched ? t('ui.invoices.sync.matched', { count: matched }) : undefined,
      });
    } catch (error) {
      if (error instanceof ApiResponseError && error.code === 'InvoiceSyncInProgress') setOutcome({ tone: 'info', title: t('ui.invoices.sync.running'), text: t('ui.invoices.sync.runningHint') });
      else if (isUncertain(error) && !isRefused(error)) setOutcome({ tone: 'warn', title: t('ui.invoices.sync.unsure'), text: t('ui.invoices.sync.unsureHint') });
      else setOutcome({ tone: 'bad', title: t('ui.invoices.sync.failed', { period: name }), text: reason(error) });
    }
    setBusy(false);
    // 沒收到回應時也可能已經拿到幾張。發票綁上之後，交易與鈴鐺也要更新。
    notifyDataChanged('transactions');
    onSynced();
  }

  const { data } = settings;
  if (!data) return settings.error ? <Note tone="warn" role="alert" className="mb-5" action={<Button type="button" variant="outline" onClick={settings.reload}>{t('ui.core.tryAgain')}</Button>}>{t('ui.invoices.settings.loadFailed')}</Note> : <div className="mb-5 h-12" />;
  if (!data.configured) return <Note className="mb-5" title={t('ui.invoices.settings.serverTitle')}>{t('ui.invoices.settings.serverHint')}</Note>;
  if (!data.connected) {
    return <Note className="mb-5" title={t('ui.invoices.settings.connectTitle')} action={<Button type="button" variant="outline" onClick={onSettings}>{t('ui.invoices.settings.connect')}</Button>}>{t('ui.invoices.settings.connectHint')}</Note>;
  }
  return (
    <section aria-label={t('ui.invoices.sync.title')} className="mb-5">
      <div className="inv-sync">
        <SelectField label={<span className="sr-only">{t('ui.invoices.sync.period')}</span>} className="inv-period" value={period} disabled={busy} onChange={(event) => setChosen(event.target.value)} options={periods.map((value) => ({ value, label: periodName(value) }))} />
        <Button type="button" variant="outline" loading={busy} disabled={!period} onClick={sync}><RefreshCw strokeWidth={1.75} aria-hidden="true" />{t('ui.invoices.sync.start')}</Button>
        <p role="status" className="type-sub min-w-0 flex-1 basis-[14rem] text-text2">{busy && t('ui.invoices.sync.busy')}</p>
      </div>
      {outcome && <Note tone={outcome.tone} role={outcome.tone === 'bad' ? 'alert' : 'status'} className="mt-3" title={outcome.title}>{outcome.text}</Note>}
    </section>
  );
}
