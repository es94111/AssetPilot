'use client';

import { Trash2, X } from 'lucide-react';
import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, IconButton } from '@/components/ui/button';
import { Money } from '@/components/ui/Money';
import { Presence } from '@/components/ui/Presence';
import { ApiResponseError, getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { DeleteDialog } from '../shared/DeleteDialog';
import { useCurrencyLabel } from '../shared/Figures';
import { ledgerApi } from '../shared/ledgerApi';
import { foreign, sumTrades, type ListedTrade } from '../shared/records';
import styles from '../shared/tabs.module.css';
import { sameRecord, TRADE_KEYS } from '../shared/tradeDraft';
import type { useSelected } from './useSelected';

const written = (count: number) => count.toLocaleString('zh-TW');

/** 買進、賣出各多少，不同幣別分開寫。 */
function Sums({ trades }: { trades: readonly ListedTrade[] }) {
  const label = useCurrencyLabel();
  return (
    <>
      {sumTrades(trades).map(({ currency, bought, sold }) => (
        <span key={currency} className="me-3 inline-flex flex-wrap gap-x-3">
          {bought > 0 && <span className="whitespace-nowrap">{label('features.stocks.common.buy', currency)} <Money value={bought} currency={foreign(currency)} /></span>}
          {sold > 0 && <span className="whitespace-nowrap">{label('features.stocks.common.sell', currency)} <Money value={sold} currency={foreign(currency)} /></span>}
        </span>
      ))}
    </>
  );
}

/** 選取後出現在底部的操作列。 */
export function SelectedBar({ selected }: { selected: ReturnType<typeof useSelected> }) {
  const { t } = useT();
  const [asking, setAsking] = useState(false);
  const { picked, able } = selected;
  return (
    <div className={styles.bar} role="region" aria-label={t('ui.invest.trades.selection')}>
      <IconButton label={t('ui.invest.trades.stop')} icon={<X />} onClick={selected.stop} />
      <p className="type-body min-w-0 flex-1 basis-40 tabular-nums" aria-live="polite">
        <b className="me-3 font-semibold">{t(picked.length ? 'ui.invest.trades.picked' : 'ui.invest.trades.pickNone', { count: written(picked.length) })}</b>
        <span className="text-text2"><Sums trades={picked} /></span>
      </p>
      {able.length > picked.length && <Button type="button" variant="ghost" className="px-2 text-accent-text hover:text-accent-text" onClick={selected.all}>{t('ui.invest.trades.pickAll', { count: written(able.length) })}</Button>}
      <Button type="button" variant="destructive" disabled={!picked.length} onClick={() => setAsking(true)}><Trash2 aria-hidden="true" strokeWidth={1.75} />{t('common.delete')}</Button>
      <Presence>{asking && <BatchDelete trades={picked} onClose={() => setAsking(false)} onDeleted={() => { setAsking(false); selected.stop(); }} />}</Presence>
    </div>
  );
}

/** 一次刪好幾筆。伺服器會整批檢查，有一筆不行就全部都不刪。 */
function BatchDelete({ trades: latest, onClose, onDeleted }: { trades: readonly ListedTrade[]; onClose: () => void; onDeleted: () => void }) {
  const { t } = useT();
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const [trades] = useState(latest); // 視窗上寫的就是會送出的那幾筆

  async function run() {
    const now = new Map((await api.list<ListedTrade>('/api/stock-transactions')).map((trade) => [trade.id, trade]));
    const left = trades.filter((trade) => now.has(trade.id));
    if (left.some((trade) => !sameRecord(now.get(trade.id)!, trade, TRADE_KEYS))) {
      notifyDataChanged('stocks');
      throw new ApiResponseError(409, t('ui.invest.trades.changed'));
    }
    if (!left.length) return { ok: true };
    const reply = await api.post('/api/stock-transactions/batch-delete', { ids: left.map((trade) => trade.id) });
    return { ok: Number.isInteger(reply?.deleted) };
  }

  const count = written(trades.length);
  return (
    <DeleteDialog
      title={t('ui.invest.trades.deleteTitle', { count })} name={t('ui.invest.trades.picked', { count })} detail={<Sums trades={trades} />}
      effects={[t('ui.invest.del.trade'), t('ui.invest.trades.allOrNone')]} done={t('ui.invest.trades.deleted', { count })} run={run} onClose={onClose} onDeleted={onDeleted}
    />
  );
}
