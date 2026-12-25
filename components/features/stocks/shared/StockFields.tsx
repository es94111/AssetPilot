'use client';

import { useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Field, SelectField } from '@/components/ui/Field';
import { Segmented } from '@/components/ui/Segmented';
import { ApiResponseError } from '@/lib/clientApi';
import { isValidStockSymbol, normalizeStockSymbol } from '@/lib/stockMarket';
import type { LedgerApi } from './ledgerApi';
import type { Holding, Market, StockType } from './model';

export interface NewStock { market: Market; symbol: string; name: string; stockType: StockType }
export const EMPTY_STOCK: NewStock = { market: 'TW', symbol: '', name: '', stockType: 'stock' };
/** 查代號時順便得到的價格，用來給建議。 */
export interface FoundPrice { price: number; date: string | null }

/** 查不到時，從台股代號的樣子猜類型。 */
const guessType = (symbol: string): StockType => (/^00\d/.test(symbol) ? 'etf' : symbol.length >= 6 ? 'warrant' : 'stock');

export function useStockTypes() {
  const { t } = useT();
  return [
    { value: 'stock', label: t('features.stocks.common.stockType.stock') },
    { value: 'etf', label: t('features.stocks.common.stockType.etf') },
    { value: 'warrant', label: t('features.stocks.common.stockType.warrant') },
  ];
}

/** 新股票的市場、代號、名稱與類型。離開代號欄時自動帶出名稱，使用者自己打的不會被蓋掉。 */
export function StockFields({ value, error, onChange, onPrice }: {
  value: NewStock; error?: string; onChange: (patch: Partial<NewStock>) => void; onPrice?: (found: FoundPrice | null) => void;
}) {
  const { t } = useT();
  const types = useStockTypes();
  const [state, setState] = useState<'' | 'looking' | 'missing' | 'failed'>('');
  const [touched, setTouched] = useState({ name: false, type: false });
  const looked = useRef('');

  async function look() {
    const symbol = normalizeStockSymbol(value.symbol, value.market), key = `${value.market}:${symbol}`;
    if (!symbol || looked.current === key || !isValidStockSymbol(symbol, value.market)) return;
    looked.current = key;
    setState('looking');
    onPrice?.(null);
    const type = value.market === 'TW' ? guessType(symbol) : 'stock';
    try {
      const response = await fetch(`/api/stocks/quote?symbol=${encodeURIComponent(symbol)}&market=${value.market}`, { credentials: 'include', cache: 'no-store' });
      const quote = await response.json().catch(() => null);
      if (looked.current !== key) return; // 代號又改過了
      if (!response.ok || quote?.status !== 'ok') {
        onChange({ ...(touched.type ? {} : { stockType: type }) });
        setState(response.ok && quote?.status === 'not_found' ? 'missing' : 'failed');
        return;
      }
      onChange({
        ...(touched.name || !quote.name ? {} : { name: String(quote.name) }),
        ...(touched.type ? {} : { stockType: (quote.stockType || type) as StockType }),
      });
      if (Number(quote.currentPrice) > 0) onPrice?.({ price: Number(quote.currentPrice), date: /^\d{4}-\d{2}-\d{2}$/.test(quote.dataDate) ? quote.dataDate : null });
      setState('');
    } catch {
      if (looked.current === key) setState('failed');
    }
  }
  const change = (patch: Partial<NewStock>) => {
    looked.current = '';
    setState('');
    onPrice?.(null);
    onChange({ ...patch, ...(touched.name ? {} : { name: '' }) });
  };

  return (
    <>
      <Segmented<Market>
        label={t('features.stocks.common.market')} value={value.market} onChange={(market) => change({ market })} className="w-full"
        options={[{ value: 'TW', label: t('features.stocks.common.marketTaiwan') }, { value: 'US', label: t('features.stocks.common.marketUs') }]}
      />
      <Field
        label={t('ui.invest.form.symbol')} value={value.symbol} error={error} autoComplete="off" autoCapitalize="characters" spellCheck={false}
        placeholder={value.market === 'US' ? 'AAPL' : '2330'}
        hint={state ? t(`ui.invest.form.${state}`) : undefined}
        onChange={(event) => change({ symbol: event.target.value.toUpperCase() })} onBlur={() => void look()}
      />
      <Field label={t('ui.invest.form.name')} value={value.name} onChange={(event) => { setTouched((old) => ({ ...old, name: event.target.value !== '' })); onChange({ name: event.target.value }); }} />
      <SelectField label={t('ui.invest.form.type')} value={value.stockType} options={types} onChange={(event) => { setTouched((old) => ({ ...old, type: true })); onChange({ stockType: event.target.value as StockType }); }} />
    </>
  );
}

/** 代號相同就是同一檔，所以新增股票重做一次也不會變兩檔：先找，沒有才新增，沒收到回應就再找一次。 */
export async function ensureStock(api: LedgerApi, stock: NewStock, note = ''): Promise<{ id: string; existed: boolean }> {
  const symbol = normalizeStockSymbol(stock.symbol, stock.market);
  const find = async () => {
    const reply = await api.get('/api/stocks');
    if (!Array.isArray(reply?.stocks)) throw new Error('unexpected response');
    return (reply.stocks as Holding[]).find((item) => item.market === stock.market && item.symbol === symbol)?.id;
  };
  const existing = await find();
  if (existing) return { id: existing, existed: true };
  let problem: unknown;
  try {
    const reply = await api.post('/api/stocks', { market: stock.market, symbol, name: stock.name.trim(), stockType: stock.stockType, note });
    if (typeof reply?.id === 'string' && reply.id) return { id: reply.id, existed: false };
  } catch (error) {
    problem = error;
  }
  const id = await find().catch(() => undefined);
  if (id) return { id, existed: false };
  throw problem instanceof ApiResponseError || problem instanceof TypeError ? problem : new Error('unexpected response');
}
