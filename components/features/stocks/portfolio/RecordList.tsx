'use client';

import { memo, useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Money } from '@/components/ui/Money';
import { Row } from '@/components/ui/Row';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { formatShares, Gain } from '../shared/Figures';
import type { Dividend, Holding, Trade } from '../shared/model';
import { amountOf, saleProfits, sum } from '../shared/tradeMath';
import type { Records } from './useRecords';

export type RecordItem = { kind: 'trade'; id: string; date: string; trade: Trade } | { kind: 'dividend'; id: string; date: string; dividend: Dividend };

/** 買賣與股利排在一起，新的在前。股利再投資和配股自動產生的買進不重複列，要改就改那一筆股利。 */
export function timeline({ trades, dividends }: { trades: readonly Trade[]; dividends: readonly Dividend[] }): RecordItem[] {
  const known = new Set(dividends.map((dividend) => dividend.id));
  return [
    ...trades.filter((trade) => !trade.linked_dividend_id || !known.has(trade.linked_dividend_id)).map((trade) => ({ kind: 'trade' as const, id: trade.id, date: trade.date, trade })),
    ...dividends.map((dividend) => ({ kind: 'dividend' as const, id: dividend.id, date: dividend.date, dividend })),
  ].sort((a, b) => b.date.localeCompare(a.date) || (a.kind === 'trade' && b.kind === 'trade' ? Number(b.trade.created_at ?? 0) - Number(a.trade.created_at ?? 0) : 0) || (a.id < b.id ? 1 : -1));
}

const FEW = 5;
/** 按「全部」馬上放這麼多，剩下的一批一批接在後面。一次全放，一千筆會讓畫面停住一秒多。 */
const FIRST_BATCH = 40;
const BATCH = 80;
const dateText = (date: string) => date.replaceAll('-', '/');

interface RowProps { item: RecordItem; /** 賣出賺賠多少。 */ profit?: number; currency?: string; onPick?: (item: RecordItem) => void }
const contentOf = (item: RecordItem): object => (item.kind === 'trade' ? item.trade : item.dividend);
/** 重新讀取後內容沒變的列不重畫。 */
function unchanged(a: RowProps, b: RowProps) {
  if (a.item.id !== b.item.id || a.item.kind !== b.item.kind || a.profit !== b.profit || a.currency !== b.currency || a.onPick !== b.onPick) return false;
  const [before, now] = [Object.entries(contentOf(a.item)), contentOf(b.item) as Record<string, unknown>];
  return before.length === Object.keys(now).length && before.every(([key, value]) => Object.is(value, now[key]));
}

const RecordRow = memo(function RecordRow({ item, profit, currency, onPick }: RowProps) {
  const { t } = useT();
  const onClick = onPick && (() => onPick(item));
  if (item.kind === 'dividend') {
    const { dividend } = item, cash = Number(dividend.cash_dividend ?? 0), shares = Number(dividend.stock_dividend_shares ?? 0);
    const detail = [dateText(item.date), cash > 0 && shares > 0 && t('ui.invest.record.stockDividend', { count: formatShares(shares) }), Number(dividend.reinvest) === 1 && t('ui.invest.record.reinvested', { count: formatShares(Number(dividend.reinvest_shares ?? 0)) })].filter(Boolean).join(' · ');
    return cash > 0
      ? <Row title={t('ui.invest.record.dividend')} detail={detail} amount={<Money value={cash} kind="income" currency={currency} />} onClick={onClick} />
      : <Row title={t('ui.invest.record.stockDividend', { count: formatShares(shares) })} detail={detail} onClick={onClick} />;
  }
  const { trade } = item, shares = Number(trade.shares), price = Number(trade.price), fee = Number(trade.fee ?? 0), tax = Number(trade.tax ?? 0), sell = trade.type === 'sell';
  const amount = amountOf(shares, price);
  return (
    <Row
      title={t(sell ? 'ui.invest.record.sell' : 'ui.invest.record.buy', { count: formatShares(shares) })}
      detail={<>{dateText(item.date)} · {t('ui.invest.each')} <Money value={price} format="price" currency={currency} />{Number(trade.day_trade) === 1 && ` · ${t('features.stocks.transactions.dayTradeBadge')}`}</>}
      amount={<Money value={sell ? sum(amount, -fee, -tax) : sum(amount, fee)} currency={currency} />}
      amountDetail={sell && profit !== undefined ? <>{t('ui.invest.record.earned')} <Gain value={profit} currency={currency} /></> : undefined}
      onClick={onClick}
    />
  );
}, unchanged);

export function RecordList({ stock, source, onEdit, onDividend }: {
  stock: Holding; source: Records;
  /** 檢視者沒有，列就不能按。 */
  onEdit?: (item: RecordItem) => void; onDividend?: () => void;
}) {
  const { t } = useT();
  const [all, setAll] = useState(false);
  const [room, setRoom] = useState(FEW);
  const { records, error, reload } = source;
  const items = useMemo(() => (records ? timeline(records) : []), [records]);
  const profits = useMemo(() => (records ? saleProfits(records.trades, records.dividends) : null), [records]);
  const currency = stock.currency === 'TWD' ? undefined : stock.currency;
  const edit = useRef(onEdit);
  edit.current = onEdit;
  const pick = useCallback((item: RecordItem) => edit.current?.(item), []);

  // 每畫完一批，讓畫面先回應捲動和按鍵，再接下一批。最後整份清單都在畫面裡，鍵盤、報讀和尋找都走得完。
  const growing = all && room < items.length;
  useEffect(() => {
    if (!growing) return;
    const timer = window.setTimeout(() => setRoom((now) => now + BATCH), 16);
    return () => window.clearTimeout(timer);
  }, [growing, room]);

  // 按鈕在清單最後面，展開後會被推到最底下。焦點移到新出現的第一筆，才能接著往下走。
  const list = useRef<HTMLUListElement>(null);
  const [opened, setOpened] = useState(0);
  useEffect(() => {
    if (!opened) return;
    const next = list.current?.children[FEW] as HTMLElement | undefined;
    (next?.querySelector<HTMLElement>('button') ?? next)?.focus({ preventScroll: true });
  }, [opened]);
  const toggle = () => {
    setAll(!all);
    setRoom(all ? FEW : FIRST_BATCH);
    if (!all) setOpened((times) => times + 1);
  };

  return (
    <Card padded={false} aria-labelledby="records-title" className="max-desktop:shadow-none">
      <header className="flex min-h-14 flex-wrap items-center gap-x-2 ps-4 pe-2">
        <h3 id="records-title" className="type-section min-w-0 flex-1">{t('ui.invest.record.title')} {records && <span className="type-body font-medium text-text2">{t('ui.invest.record.count', { count: items.length })}</span>}</h3>
        {onDividend && <Button type="button" variant="ghost" className="px-3 text-accent-text hover:text-accent-text" onClick={onDividend}>{t('ui.invest.dividend')}</Button>}
      </header>
      {!records ? (error ? <ErrorState error={error} onRetry={reload} className="py-6" /> : <SkeletonRows count={3} />)
        : !items.length ? <p className="type-body px-4 pb-5 text-text2">{t('ui.invest.record.empty')}</p>
          : (
            <ul ref={list} aria-busy={growing || undefined}>
              {items.slice(0, room).map((item, i) => (
                <li
                  key={`${item.kind}${item.id}`} data-record={item.kind} tabIndex={i === FEW && !onEdit ? -1 : undefined}
                  className="outline-none [content-visibility:auto] [contain-intrinsic-block-size:auto_4rem]"
                >
                  <RecordRow item={item} profit={profits?.get(item.id)} currency={currency} onPick={onEdit && pick} />
                </li>
              ))}
            </ul>
          )}
      {items.length > FEW && (
        <button type="button" aria-expanded={all} onClick={toggle} className="type-body min-h-12 w-full border-t border-line px-4 font-medium text-accent-text hover:bg-surface2/60 focus-visible:-outline-offset-2">
          {all ? t('ui.invest.record.less') : t('ui.invest.record.all', { count: items.length })}
        </button>
      )}
    </Card>
  );
}
