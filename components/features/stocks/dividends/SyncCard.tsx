'use client';

import { RefreshCw } from 'lucide-react';
import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { cn } from '@/lib/utils';
import { syncDividends, useDividendSync, type SyncResult } from './sync';

const FEW = 5;

/** 自動查股利：按鈕、正在查、查完補了幾筆，以及要自己確認的。 */
export function SyncCard() {
  const { t } = useT();
  const { busy, result } = useDividendSync();
  return (
    <Card aria-labelledby="sync-title">
      <div className="flex flex-wrap items-center gap-x-4 gap-y-3">
        <div className="min-w-0 flex-1 basis-48">
          <h2 id="sync-title" className="type-section">{t('ui.invest.div.sync')}</h2>
          <p className="type-body text-text2">{t(busy ? 'ui.invest.div.syncingHint' : 'ui.invest.div.syncHint')}</p>
        </div>
        <Button type="button" variant="outline" aria-disabled={busy || undefined} aria-busy={busy || undefined} onClick={() => void syncDividends()}>
          <RefreshCw aria-hidden="true" strokeWidth={1.75} className={cn(busy && 'animate-spin')} />{t(busy ? 'ui.invest.div.syncing' : 'ui.invest.div.syncStart')}
        </Button>
      </div>
      <div role="status">{result && <Result result={result} />}</div>
    </Card>
  );
}

function Result({ result }: { result: SyncResult }) {
  const { t } = useT();
  const [all, setAll] = useState(false);
  if (result.kind !== 'done') {
    const text = result.kind === 'offline' ? t('ui.invest.div.syncOffline') : result.kind === 'unsure' ? t('ui.invest.div.syncUnsure') : result.forbidden ? t('ui.invest.save.forbidden') : result.message;
    return <p className="type-body mt-3 rounded-control bg-warn-soft px-4 py-3 forced-colors:border">{text}</p>;
  }
  const { issues, synced, skipped, message } = result;
  return (
    <div className="mt-3 grid gap-3">
      <p className="type-row font-semibold">{message || [t(synced ? 'ui.invest.div.synced' : 'ui.invest.div.syncedNone', { count: synced }), skipped > 0 && t('ui.invest.div.skipped', { count: skipped })].filter(Boolean).join('，')}</p>
      {issues.length > 0 && (
        <div className="rounded-control bg-warn-soft px-4 py-3 forced-colors:border" data-testid="dividend-reviews">
          <h3 className="type-row font-semibold">{t('ui.invest.div.review', { count: issues.length })}</h3>
          <p className="type-sub text-text2">{t('ui.invest.div.reviewHint')}</p>
          <ul className="type-body mt-2 grid list-disc gap-1.5 ps-5">{(all ? issues : issues.slice(0, FEW)).map((issue, i) => <li key={i} className="[overflow-wrap:anywhere]">{issue}</li>)}</ul>
          {issues.length > FEW && <Button type="button" variant="outline" className="mt-3" aria-expanded={all} onClick={() => setAll(!all)}>{all ? t('ui.invest.record.less') : t('ui.invest.div.reviewAll', { count: issues.length })}</Button>}
        </div>
      )}
    </div>
  );
}
