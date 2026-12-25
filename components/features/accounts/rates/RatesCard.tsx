'use client';

import { RefreshCw } from 'lucide-react';
import { useState } from 'react';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import { Row } from '@/components/ui/Row';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { Switch } from '@/components/ui/Switch';
import { useToast } from '@/components/ui/Toast';
import { getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { currencyName } from '@/lib/currencyName';
import { clock } from '../../home/Notices';
import type { Loaded } from '../../home/useHomeData';
import { rateText } from '../detail/DetailBody';
import type { Rates } from '../model';
import { isUncertain, write } from '../save';
import { useWords } from '../words';

/** 匯率：每種外幣一列，按了可以改或刪。自動更新是個人設定，共用帳本沒有。 */
export function RatesCard({ rates, missing, timezone, canWrite, onEdit }: {
  rates: Loaded<Rates> & { reload: () => void };
  /** 有餘額卻沒有匯率的幣別。 */
  missing: string[];
  timezone: string; canWrite: boolean; onEdit: (currency: string) => void;
}) {
  const { t, reason } = useWords();
  const show = useToast();
  const [syncing, setSyncing] = useState(false);
  const [switching, setSwitching] = useState<boolean | null>(null);
  const list = rates.data?.rates.filter(({ currency }) => currency !== 'TWD') ?? [];
  const settings = rates.data?.settings;
  const auto = switching ?? !!settings?.autoUpdate;

  async function sync() {
    setSyncing(true);
    try {
      const reply = await write<{ message?: string }>('POST', '/api/exchange-rates/refresh', { currencies: list.map(({ currency }) => currency) }, getActiveLedgerId(), (data) => Array.isArray(data?.rates));
      show(reply.message || t('features.accounts.messages.ratesUpdated'), 'success');
    } catch (failure) {
      show(isUncertain(failure) ? t('ui.accounts.rates.syncFailed') : reason(failure), 'error');
    }
    notifyDataChanged('exchange-rates');
    setSyncing(false);
  }

  async function toggle(on: boolean) {
    if (switching !== null) return;
    setSwitching(on);
    try {
      await write('PUT', '/api/exchange-rates/settings', { autoUpdate: on }, getActiveLedgerId(), (data) => !!data?.settings);
    } catch (failure) {
      show(t('ui.accounts.rates.switchFailed', { reason: reason(failure) }), 'error');
    }
    rates.reload();
    // 等重讀的結果出來再放開，開關才不會先跳回去。
    window.setTimeout(() => setSwitching(null), 600);
  }

  return (
    <Card padded={false} aria-labelledby="acct-rates" data-accounts-rates="">
      <CardHeader
        id="acct-rates" title={t('ui.accounts.rates.title')} className="acct-card-head"
        action={canWrite && rates.data ? <Button type="button" variant="ghost" className="-my-2 -me-3 px-3 text-accent-text" onClick={() => onEdit('')}>{t('ui.accounts.rates.add')}</Button> : undefined}
      />
      {!rates.data ? (rates.error ? <ErrorState className="py-4" error={rates.error} onRetry={rates.reload} /> : <SkeletonRows count={2} />) : (
        <>
          {missing.length > 0 && (
            <div className="acct-pad pb-3">
              <div className="acct-note is-warn">
                <p>{t('ui.accounts.rates.missing', { currencies: missing.join('、') })}</p>
                {canWrite && missing.map((currency) => <Button key={currency} type="button" variant="outline" onClick={() => onEdit(currency)}>{t('ui.accounts.rates.fill', { currency })}</Button>)}
              </div>
            </div>
          )}
          {list.length > 0 ? (
            <ul className="acct-rows">
              {list.map(({ currency, rateToTwd }) => (
                <li key={currency}>
                  <Row title={currencyName(currency)} detail={t('ui.accounts.rates.unit', { currency })} amount={<span className="tabular-nums">{rateText(rateToTwd)}</span>} onClick={canWrite ? () => onEdit(currency) : undefined} />
                </li>
              ))}
            </ul>
          ) : !missing.length && <p className="acct-pad type-body pb-4 text-text2">{t(canWrite ? 'ui.accounts.rates.empty' : 'features.accounts.fx.empty')}</p>}
          <div className="acct-pad acct-rates-foot">
            {canWrite && !settings?.sharedLedger && <Switch label={t('features.accounts.fx.autoUpdate')} hint={t('ui.accounts.rates.autoHint')} checked={auto} disabled={switching !== null} onChange={toggle} />}
            {settings?.sharedLedger && <p className="type-sub py-1 text-text2">{t('ui.accounts.rates.shared')}</p>}
            <div className="flex flex-wrap items-center justify-between gap-x-3">
              <p className="type-sub text-text2">{settings?.lastSyncedAt ? t('ui.accounts.rates.updated', { time: clock(settings.lastSyncedAt, timezone) }) : t('ui.accounts.rates.never')}</p>
              {canWrite && list.length > 0 && <Button type="button" variant="ghost" className="-me-3 px-3 text-accent-text" loading={syncing} onClick={sync}><RefreshCw aria-hidden="true" strokeWidth={1.75} />{t('ui.accounts.rates.sync')}</Button>}
            </div>
          </div>
        </>
      )}
    </Card>
  );
}
