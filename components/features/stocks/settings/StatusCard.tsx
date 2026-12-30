'use client';

import { ChevronRight } from 'lucide-react';
import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Card, CardHeader } from '@/components/ui/Card';
import { Field } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { Presence } from '@/components/ui/Presence';
import { Row } from '@/components/ui/Row';
import { Switch } from '@/components/ui/Switch';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError, getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { byHolding } from '../shared/DividendForm';
import { StockTags, useDayName } from '../shared/Figures';
import { FormSheet } from '../shared/FormSheet';
import { ledgerApi } from '../shared/ledgerApi';
import { asPortfolio, isPriced, type Holding } from '../shared/model';
import { foreign, stockName } from '../shared/records';
import { parseNumber } from '../shared/tradeMath';
import { useRecordSave } from '../shared/useRecordSave';

const FEW = 6;

/** 每一檔現在用的股價與有沒有下市。按了可以自己填股價、標示下市。 */
export function StatusCard({ stocks, today, canWrite }: { stocks: readonly Holding[]; today: string; canWrite: boolean }) {
  const { t } = useT();
  const dayName = useDayName(today);
  const [all, setAll] = useState(false);
  const [editing, setEditing] = useState<Holding | null>(null);
  const rows = byHolding(stocks);
  return (
    <Card padded={false} aria-labelledby="status-title">
      <CardHeader id="status-title" title={t('ui.invest.set.status')} level={3} className="px-4 pt-4 pb-1" />
      <p className="type-sub px-4 pb-2 text-text2">{t('ui.invest.set.statusHint')}</p>
      {!stocks.length ? <p className="type-body px-4 pb-5 text-text2">{t('ui.invest.noneHeld')}</p> : (
        <ul>
          {(all ? rows : rows.slice(0, FEW)).map((stock) => (
            <li key={stock.id} data-status={stock.symbol}>
              <Row
                title={stockName(stock)} detail={<>{stock.symbol} <StockTags stock={stock} /></>}
                amount={isPriced(stock) ? <Money value={stock.currentPrice} format="price" currency={foreign(stock.currency)} /> : <span className="type-body text-warn">{t('ui.invest.noPrice')}</span>}
                amountDetail={isPriced(stock) && stock.quoteDate ? t('ui.invest.priceOf', { day: dayName(stock.quoteDate) }) : undefined}
                trailing={canWrite && <ChevronRight aria-hidden="true" className="size-4 shrink-0 text-text2" />} onClick={canWrite ? () => setEditing(stock) : undefined}
              />
            </li>
          ))}
        </ul>
      )}
      {rows.length > FEW && (
        <button type="button" aria-expanded={all} onClick={() => setAll(!all)} className="type-body min-h-12 w-full border-t border-line px-4 font-medium text-accent-text hover:bg-surface2/60 focus-visible:-outline-offset-2">
          {all ? t('ui.invest.record.less') : t('ui.invest.set.allStocks', { count: rows.length })}
        </button>
      )}
      <Presence>{editing && canWrite && <StatusForm stock={editing} onClose={() => setEditing(null)} />}</Presence>
    </Card>
  );
}

function StatusForm({ stock, onClose }: { stock: Holding; onClose: () => void }) {
  const { t } = useT();
  const show = useToast();
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const first = isPriced(stock) ? String(stock.currentPrice) : '', name = stockName(stock);
  const [text, setText] = useState(first), [delisted, setDelisted] = useState(stock.delisted), [tried, setTried] = useState(false);
  const { save, change } = useRecordSave();
  const price = parseNumber(text), repriced = text.trim() !== first, bad = repriced && !price;

  function submit() {
    setTried(true);
    if (bad) return;
    if (!repriced && delisted === stock.delisted) return onClose();
    void change(async () => {
      const now = asPortfolio(await api.get('/api/stocks'))?.stocks.find(({ id }) => id === stock.id);
      if (!now) throw new ApiResponseError(409, t('ui.invest.form.gone'));
      if (now.delisted !== stock.delisted || (repriced && now.currentPrice !== stock.currentPrice)) {
        notifyDataChanged('stocks');
        throw new ApiResponseError(409, t('ui.invest.form.changedElsewhere'));
      }
      // 只送有改的那一項，另一項才不會被舊的內容蓋掉。
      return api.post('/api/stocks/batch-price', { updates: [{ stockId: stock.id, ...(repriced && { currentPrice: price }), ...(delisted !== stock.delisted && { delisted }) }] });
    }, () => { show(t('ui.invest.form.edited', { name }), 'success'); onClose(); });
  }
  const currency = foreign(stock.currency);
  return (
    <FormSheet title={name} description={name === stock.symbol ? undefined : stock.symbol} save={save} dirty={repriced || delisted !== stock.delisted} saveLabel={t('ui.add.saveEdit')} onSubmit={submit} onClose={onClose}>
      <Field
        label={currency ? t('ui.invest.form.priceIn', { currency }) : t('ui.invest.form.price')} inputMode="decimal" autoComplete="off" value={text}
        hint={t(delisted ? 'ui.invest.set.priceHintDelisted' : 'ui.invest.set.priceHint')} error={tried && bad ? t('ui.invest.form.error.price') : undefined} onChange={(event) => setText(event.target.value)}
      />
      <Switch label={t('ui.invest.delisted')} hint={t('ui.invest.set.delistedHint')} checked={delisted} onChange={setDelisted} />
    </FormSheet>
  );
}
