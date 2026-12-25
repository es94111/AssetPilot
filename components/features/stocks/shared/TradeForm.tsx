'use client';

import { useMemo, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Change } from '@/components/ui/Change';
import Disclosure from '@/components/ui/Disclosure';
import { Field, SelectField, TextareaField } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { Segmented } from '@/components/ui/Segmented';
import { Switch } from '@/components/ui/Switch';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError, notifyDataChanged } from '@/lib/clientApi';
import { formatPrice } from '@/lib/money';
import { isValidStockSymbol, normalizeStockSymbol } from '@/lib/stockMarket';
import { Button } from '@/components/ui/button';
import { Gain, formatShares, useDayName } from './Figures';
import { FormSheet } from './FormSheet';
import { AccountField, ContextError, PreviewLine, Suggest } from './FormParts';
import { EMPTY_STOCK, ensureStock, StockFields, type FoundPrice } from './StockFields';
import { bodyOf, canDayTrade, checkDraft, draftOf, emptyDraft, isSameTrade, previewOf, sameRecord, TRADE_KEYS, type TradeDraft } from './tradeDraft';
import { isPriced, type Holding, type Trade } from './model';
import { isSecurities, useFormContext, useReadyToSave, usualAccount } from './useFormContext';
import { useRecordSave } from './useRecordSave';

const NEW = '~new';
const other = (stock: { currency?: string }) => (stock.currency && stock.currency !== 'TWD' ? stock.currency : undefined);

export interface TradeFormProps {
  stocks: readonly Holding[];
  /** 從個股打開時帶好的那一檔。沒有就讓使用者選，或加入新的股票。 */
  stockId?: string;
  type?: 'buy' | 'sell';
  /** 要修改的那一筆。 */
  trade?: Trade;
  onClose: () => void;
  onSaved?: (stockId: string) => void;
  /** 修改時底部的「刪除」。 */
  onDelete?: () => void;
}

/** 記買進、記賣出、修改買賣。寫出手續費、稅、合計；賣出時寫剩幾股、大約賺賠多少。 */
export function TradeForm({ stocks, stockId: given, type = 'buy', trade, onClose, onSaved, onDelete }: TradeFormProps) {
  const { t } = useT();
  const show = useToast();
  const [stockId, setStockId] = useState(trade?.stock_id ?? given ?? (stocks.length ? '' : NEW));
  const [fresh, setFresh] = useState(EMPTY_STOCK);
  const [found, setFound] = useState<FoundPrice | null>(null);
  const context = useFormContext(stockId && stockId !== NEW ? stockId : undefined);
  const { api, accounts, settings, records, today } = context;
  const dayName = useDayName(today);
  const [patch, setPatch] = useState<Partial<TradeDraft>>({});
  const [tried, setTried] = useState(false);
  const { save, create, change } = useRecordSave();
  const readyToSave = useReadyToSave(context, save);

  const existing = stocks.find((item) => item.id === stockId);
  const stock = existing ?? { ...fresh, symbol: normalizeStockSymbol(fresh.symbol, fresh.market), currency: fresh.market === 'US' ? 'USD' : 'TWD' };
  const currency = other(stock);
  const chosen = stockId !== '';

  // 沒改過的欄位跟著資料走：帳戶用上次用的，手續費空白代表自動算。
  const start = useMemo(() => {
    if (trade) return draftOf(trade, stock, settings);
    const used = (records?.trades ?? []).filter((item) => !item.linked_dividend_id).sort((a, b) => b.date.localeCompare(a.date)).map((item) => item.account_id);
    return { ...emptyDraft(type, today), accountId: accounts && (stockId === NEW || records) ? usualAccount(accounts, used) : '' };
  }, [trade, stock.market, stock.symbol, stock.stockType, settings, records, accounts, type, today, stockId]);
  const draft: TradeDraft = { ...start, ...patch };
  const set = (next: Partial<TradeDraft>) => setPatch((old) => ({ ...old, ...next }));

  const sell = draft.type === 'sell';
  const dayTrade = canDayTrade(draft, stock, isSecurities(accounts?.find((account) => account.id === draft.accountId)));
  const live = { ...draft, dayTrade: dayTrade && draft.dayTrade };
  const preview = previewOf(live, stock, settings, stockId === NEW ? { trades: [], dividends: [] } : records, trade?.id);
  const { room } = preview;
  const errors = checkDraft(draft, stock, room, trade);
  const symbolBad = stockId === NEW && !isValidStockSymbol(stock.symbol, stock.market);
  const say = (key: 'date' | 'shares' | 'price' | 'fee' | 'tax') => {
    const error = errors[key];
    // 賣超過要馬上說，其他的等按了「存好」再說。
    if (!error || (!tried && error !== 'over' && error !== 'none')) return undefined;
    return t(`ui.invest.form.error.${error}`, { count: formatShares(room?.max ?? 0) });
  };

  const suggested = existing ? (isPriced(existing) ? { price: existing.currentPrice, date: existing.quoteDate ?? null } : null) : found;
  /** 這次加入的新股票。代號改過就不是同一檔。 */
  const created = useRef({ key: '', id: '' });

  async function undo(id: string, name: string) {
    try {
      await api.remove(`/api/stock-transactions/${id}`);
      show(t('ui.invest.undone', { name }), 'success');
    } catch {
      show(t('ui.invest.undoFailed'), 'error');
    }
    notifyDataChanged('stocks');
  }

  function submit() {
    setTried(true);
    if (!chosen || symbolBad || Object.keys(errors).length) return;
    // 沒有之前的紀錄，就分不出是不是重複，也不知道能賣幾股。沒有帳戶，就不知道能不能當沖、該記在哪裡。
    if (!readyToSave()) return;
    const name = stock.name.trim() || stock.symbol;
    const summary = t(sell ? 'ui.invest.form.savedSell' : 'ui.invest.form.savedBuy', { name, count: draft.shares.trim() });
    if (trade) {
      void change(async () => {
        const now = (await api.list<Trade>(`/api/stock-transactions?stockId=${encodeURIComponent(trade.stock_id)}`)).find((item) => item.id === trade.id);
        if (!now || !sameRecord(now, trade, TRADE_KEYS)) {
          notifyDataChanged('stocks');
          throw new ApiResponseError(409, t(now ? 'ui.invest.form.changedElsewhere' : 'ui.invest.form.gone'));
        }
        return api.put(`/api/stock-transactions/${trade.id}`, bodyOf(draft, trade.stock_id, dayTrade));
      }, () => {
        show(t('ui.invest.form.edited', { name }), 'success');
        onClose();
        onSaved?.(trade.stock_id);
      });
      return;
    }
    let known = new Set((records?.trades ?? []).map((item) => item.id));
    const key = `${fresh.market}:${stock.symbol}`;
    let target = existing?.id ?? (created.current.key === key ? created.current.id : '');
    const list = () => api.list<Trade>(`/api/stock-transactions?stockId=${encodeURIComponent(target)}`);
    void create({
      async send(clientRef) {
        if (!target) {
          const made = await ensureStock(api, fresh);
          if (made.existed) {
            target = made.id;
            known = new Set((await list()).map((item) => item.id));
          }
          target = made.id;
          created.current = { key, id: made.id };
        }
        return api.post('/api/stock-transactions', { ...bodyOf(draft, target, dayTrade), clientRef });
      },
      find: async () => (target ? (await list()).find((item) => isSameTrade(item, bodyOf(draft, target, dayTrade), known))?.id ?? null : null),
      update: (id) => api.put(`/api/stock-transactions/${id}`, bodyOf(draft, target, dayTrade)),
    }, (id, earlier) => {
      show(earlier ? t('ui.invest.form.savedEarlier', { item: summary }) : summary, 'success', { action: { label: t('ui.invest.undo'), onClick: () => void undo(id, name) } });
      onClose();
      onSaved?.(target);
    });
  }

  const lots = [...stocks].sort((a, b) => Number(b.totalShares > 0) - Number(a.totalShares > 0) || a.name.localeCompare(b.name, 'zh-Hant'));
  const title = trade ? t(sell ? 'ui.invest.form.editSell' : 'ui.invest.form.editBuy') : t(sell ? 'ui.invest.sell' : 'ui.invest.buy');

  return (
    <FormSheet
      title={title} description={existing && (given || trade) ? `${existing.name || existing.symbol} ${existing.symbol}` : undefined}
      save={save} dirty={Object.keys(patch).length > 0 || fresh !== EMPTY_STOCK} saveLabel={trade ? t('ui.add.saveEdit') : undefined}
      extra={trade && onDelete && <Button type="button" variant="ghost" className="text-danger hover:text-danger" disabled={save.state !== 'idle'} onClick={onDelete}>{t('common.delete')}</Button>}
      onSubmit={submit} onClose={onClose}
    >
      <ContextError context={context} />
      {!given && !trade && (
        <fieldset disabled={save.tied} className="contents">
          {stocks.length > 0 && (
            <SelectField label={t('features.stocks.common.stockLabel')} value={stockId} hint={save.tied ? t('ui.invest.form.tied') : undefined} error={tried && !chosen ? t('ui.invest.form.error.stock') : undefined} onChange={(event) => { setStockId(event.target.value); setPatch(({ accountId: _, ...rest }) => rest); }}>
              <option value="" disabled>{t('ui.invest.form.pickStock')}</option>
              {lots.map((item) => <option key={item.id} value={item.id}>{item.name && item.name !== item.symbol ? `${item.name} ${item.symbol}` : item.symbol}</option>)}
              {!sell && <option value={NEW}>{t('ui.invest.form.newStock')}</option>}
            </SelectField>
          )}
          {stockId === NEW && <StockFields value={fresh} error={tried && symbolBad ? t('ui.invest.form.error.symbol') : undefined} onChange={(next) => setFresh((old) => ({ ...old, ...next }))} onPrice={setFound} />}
        </fieldset>
      )}
      {stockId !== NEW && (
        <Segmented
          label={t('ui.invest.form.direction')} value={draft.type} onChange={(next) => set({ type: next })} className="w-full"
          options={[{ value: 'buy', label: t('features.stocks.common.buy') }, { value: 'sell', label: t('features.stocks.common.sell') }]}
        />
      )}
      <Field label={t('features.stocks.common.date')} type="date" value={draft.date} error={say('date')} hint={draft.date > today ? t('ui.invest.form.future') : undefined} onChange={(event) => set({ date: event.target.value })} />
      <div className="grid items-start gap-4 grid-cols-[repeat(auto-fit,minmax(min(9rem,100%),1fr))]">
        <div>
          <Field
            label={t('features.stocks.common.shares')} inputMode="decimal" autoComplete="off" suffix={t('ui.invest.form.unit')} value={draft.shares} error={say('shares')}
            hint={sell && room && !errors.shares?.match(/over|none/) ? t(room.limitedLater ? 'ui.invest.form.canSellLater' : 'ui.invest.form.canSell', { count: formatShares(room.max) }) : undefined}
            onChange={(event) => set({ shares: event.target.value })}
          />
          {sell && room && room.max > 0 && <Suggest onClick={() => set({ shares: String(room.max) })}>{t('ui.invest.form.sellAll')}</Suggest>}
        </div>
        <div>
          <Field label={currency ? t('ui.invest.form.priceIn', { currency }) : t('ui.invest.form.price')} inputMode="decimal" autoComplete="off" value={draft.price} error={say('price')} onChange={(event) => set({ price: event.target.value })} />
          {suggested && !trade && (
            <Suggest onClick={() => set({ price: String(suggested.price) })}>
              {t(dayName(suggested.date) ? 'ui.invest.form.usePriceOf' : 'ui.invest.form.usePrice', { price: formatPrice(suggested.price), day: dayName(suggested.date) })}
            </Suggest>
          )}
        </div>
      </div>
      <AccountField context={context} value={draft.accountId} onChange={(accountId) => set({ accountId })} label={t('ui.invest.form.account')} none={t('ui.add.noAccount')} />
      {dayTrade && <Switch label={t('ui.invest.form.dayTrade')} hint={t('ui.invest.form.dayTradeHint')} checked={draft.dayTrade} onChange={(checked) => set({ dayTrade: checked })} />}
      <Disclosure title={t('ui.invest.form.more')} open={Boolean((tried && (errors.fee || errors.tax)) || (trade && (start.fee || start.tax || start.note))) || undefined}>
        <div className="grid gap-4">
          <div className="grid items-start gap-4 grid-cols-[repeat(auto-fit,minmax(min(9rem,100%),1fr))]">
            <Field label={t('features.stocks.transactions.feeLabel')} inputMode="decimal" autoComplete="off" value={draft.fee} error={say('fee')} placeholder={t('features.stocks.common.autoCalculate')} onChange={(event) => set({ fee: event.target.value })} />
            {sell && <Field label={t('features.stocks.transactions.taxLabel')} inputMode="decimal" autoComplete="off" value={draft.tax} error={say('tax')} placeholder={t('features.stocks.common.autoCalculate')} onChange={(event) => set({ tax: event.target.value })} />}
          </div>
          <TextareaField label={t('ui.invest.form.note')} optional rows={2} value={draft.note} onChange={(event) => set({ note: event.target.value })} />
        </div>
      </Disclosure>
      <section aria-label={t('ui.invest.form.preview')} className="rounded-control bg-surface2 px-4 py-3 forced-colors:border">
        <dl className="grid gap-1.5" data-testid="trade-preview">
          <PreviewLine label={t('ui.invest.form.amount')}><Money value={preview.amount} currency={currency} /></PreviewLine>
          <PreviewLine label={t(draft.fee.trim() ? 'features.stocks.transactions.feeLabel' : 'ui.invest.form.feeAuto')}><Money value={preview.fee} currency={currency} /></PreviewLine>
          {sell && <PreviewLine label={t(draft.tax.trim() ? 'features.stocks.transactions.taxLabel' : 'ui.invest.form.taxAuto')}><Money value={preview.tax} currency={currency} /></PreviewLine>}
          <PreviewLine strong label={t(sell ? 'ui.invest.form.receive' : 'ui.invest.form.pay')}><Money value={preview.total} currency={currency} /></PreviewLine>
          {sell && <PreviewLine label={t('ui.invest.form.profit')}>{preview.sale ? <><Gain value={preview.sale.profit} currency={currency} />{preview.sale.rate !== null && <Change percent={preview.sale.rate} className="ms-2" />}</> : '—'}</PreviewLine>}
          {preview.left !== null && preview.left >= 0 && <PreviewLine label={t('ui.invest.form.left')}>{t('features.stocks.portfolio.shareUnit', { count: formatShares(preview.left) })}</PreviewLine>}
        </dl>
      </section>
    </FormSheet>
  );
}
