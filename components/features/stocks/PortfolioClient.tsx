'use client';

import Link from 'next/link';
import { useEffect, useMemo, useRef, useState, useSyncExternalStore } from 'react';
import { Stale } from '@/components/features/home/Notices';
import { useHomeData } from '@/components/features/home/useHomeData';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Button, buttonVariants } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { Presence } from '@/components/ui/Presence';
import { Sheet } from '@/components/ui/Sheet';
import { Skeleton, SkeletonRows } from '@/components/ui/Skeleton';
import { useToast } from '@/components/ui/Toast';
import { usePendingReload } from '@/hooks/usePendingReload';
import { getActiveLedgerId, isNetworkError, notifyDataChanged } from '@/lib/clientApi';
import { partsInTz } from '@/lib/userTime';
import { Allocation } from './portfolio/Allocation';
import { HoldingList } from './portfolio/HoldingList';
import styles from './portfolio/invest.module.css';
import { updatePrices } from './portfolio/prices';
import type { RecordItem } from './portfolio/RecordList';
import { StockActions, StockDetail, type StockAction } from './portfolio/StockDetail';
import { StockDialogs, type Doing } from './portfolio/StockDialogs';
import { Summary, SummarySkeleton } from './portfolio/Summary';
import { DESKTOP, useOpenStock } from './portfolio/useOpenStock';
import { useRecords } from './portfolio/useRecords';
import { StockSettings } from './settings/StockSettings';
import { StockTags } from './shared/Figures';
import { ledgerApi } from './shared/ledgerApi';
import { asPortfolio, firstToShow, isDate, isHeld, totalsOf, type Holding } from './shared/model';
import { useToday } from './shared/useToday';

const subscribe = (listener: () => void) => {
  const query = window.matchMedia(DESKTOP);
  query.addEventListener('change', listener);
  return () => query.removeEventListener('change', listener);
};
export function PortfolioSkeleton() {
  const { t } = useT();
  return (
    <>
      <PageHeader title={t('ui.shell.nav.invest')} />
      <div className={styles.page}>
        <SummarySkeleton />
        <div className={styles.columns}>
          <Card padded={false} className="py-3"><SkeletonRows count={7} /></Card>
          <Card className="max-desktop:hidden"><Skeleton className="h-7 w-40" /><Skeleton className="mt-3 h-10 w-52" /><Skeleton className="mt-4 h-72 w-full" /></Card>
        </div>
      </div>
    </>
  );
}

/** 投資總覽：總市值、持股清單、個股、買進賣出。 */
export default function PortfolioClient() {
  const { t } = useT();
  const show = useToast();
  const { activeId, timezone, canWrite } = useActiveLedger();
  const desktop = useSyncExternalStore(subscribe, () => window.matchMedia(DESKTOP).matches, () => false);
  const today = useToday(timezone);
  const loaded = useHomeData<unknown>('/api/stocks');
  const portfolio = useMemo(() => asPortfolio(loaded.data), [loaded.data]);
  const asking = usePendingReload(portfolio?.portfolioSummary.dayChangePending === true, loaded.at, loaded.reload);
  const { openId, open } = useOpenStock(desktop);
  const [doing, setDoing] = useState<Doing | null>(null);
  const [busy, setBusy] = useState(false);
  const page = useRef<HTMLDivElement>(null);

  const stocks = portfolio?.stocks ?? NONE;
  const opened = stocks.find((stock) => stock.id === openId);
  // 電腦右邊不留白。
  const first = useMemo(() => firstToShow(stocks), [stocks]);
  const stock = opened ?? (desktop ? first : undefined);
  const source = useRecords(stock?.id ?? null);

  // 網址指到的股票已經不在（刪掉了、別的帳本的）就收起來。剛加入的還不在舊的清單裡，要等之後讀到的那一份才算。
  const added = useRef(0);
  const gone = portfolio !== null && !loaded.recalled && !loaded.loading && openId !== null && !opened && !doing;
  useEffect(() => { if (gone && loaded.started > added.current) open(null); }, [gone, loaded.started, open]);

  const totals = useMemo(() => (portfolio ? totalsOf(portfolio) : null), [portfolio]);
  if (!portfolio || !totals || !today) {
    const odd = loaded.data && !loaded.loading ? new Error('unexpected response') : null;
    if (!loaded.error && !odd) return <PortfolioSkeleton />;
    return <><PageHeader title={t('ui.shell.nav.invest')} /><LoadErrorState error={loaded.error ?? odd} onRetry={loaded.reload} /></>;
  }

  const api = ledgerApi(activeId || getActiveLedgerId());
  const dateOf = (ms: number) => { const now = partsInTz(timezone, ms); return `${now.year}-${String(now.month).padStart(2, '0')}-${String(now.day).padStart(2, '0')}`; };
  const dayDate = isDate(portfolio.portfolioSummary.dayDate) ? portfolio.portfolioSummary.dayDate : null;

  async function refresh(wanted: readonly Holding[]) {
    if (busy) return;
    setBusy(true);
    try {
      const { updated, failed } = await updatePrices(api, wanted);
      const names = failed.slice(0, 5).map((item) => item.name || item.symbol).join('、') + (failed.length > 5 ? t('ui.invest.refreshMore', { count: failed.length }) : '');
      if (!updated.length && !failed.length) show(t('ui.invest.refreshNone'), 'info');
      else if (!failed.length) show(t('ui.invest.refreshed', { count: updated.length }), 'success');
      else show(t(updated.length ? 'ui.invest.refreshedSome' : 'ui.invest.refreshedNone', { count: updated.length, names }), 'error', { duration: 12_000 });
      if (updated.length) notifyDataChanged('stocks');
    } catch (error) {
      show(t(isNetworkError(error) ? 'ui.invest.refreshOffline' : 'ui.invest.refreshFailed'), 'error');
    } finally {
      setBusy(false);
    }
  }

  async function toggleDelisted(target: Holding, delisted: boolean, undo = false) {
    const name = target.name || target.symbol;
    try {
      const reply = await api.post('/api/stocks/batch-price', { updates: [{ stockId: target.id, delisted }] });
      if (reply?.ok !== true) throw new Error('unexpected response');
      show(t(delisted ? 'ui.invest.delistedDone' : 'ui.invest.relistedDone', { name }), 'success', undo ? undefined : { action: { label: t('ui.invest.undo'), onClick: () => void toggleDelisted(target, !delisted, true) } });
    } catch (error) {
      show(t(isNetworkError(error) ? 'ui.invest.save.offline' : 'ui.invest.save.changeUnsure'), 'error');
    }
    notifyDataChanged('stocks');
  }

  function act(target: Holding, action: StockAction) {
    if (action === 'refresh') void refresh([target]);
    else if (action === 'delist') void toggleDelisted(target, !target.delisted);
    else setDoing({ kind: action, stock: target });
  }

  const dialogs = (
    <Presence>{doing && <StockDialogs
      doing={doing} stocks={stocks} source={source} api={api} onChange={setDoing} onOpen={(id) => { if (!desktop) return; added.current = Date.now(); open(id); }}
      onStockDeleted={() => { open(null); setTimeout(() => page.current?.querySelector<HTMLElement>('#holdings-title')?.focus(), 300); }}
    />}</Presence>
  );
  const actions = stock && canWrite && <StockActions stock={stock} busy={busy} onAction={(action) => act(stock, action)} />;
  const detail = stock && (
    <StockDetail
      stock={stock} stocks={stocks} source={source} portfolioValue={totals.value} today={today} dateOf={dateOf} plain={!desktop} actions={actions || undefined}
      onEdit={canWrite ? (item: RecordItem) => setDoing({ kind: 'edit', stock, item }) : undefined} onDividend={canWrite ? () => setDoing({ kind: 'dividend', stock }) : undefined}
    />
  );
  const inSheet = !desktop && stock !== undefined;

  return (
    <>
      <PageHeader title={t('ui.shell.nav.invest')} />
      <div ref={page} className={styles.page}>
        {Boolean(loaded.error) && <Stale error={loaded.error} at={loaded.at} timezone={timezone} onRetry={loaded.reload} />}
        {!stocks.length ? (
          <Card>
            <EmptyState
              title={t(canWrite ? 'ui.invest.empty' : 'ui.invest.emptyViewer')} hint={canWrite ? t('ui.invest.emptyHint') : undefined}
              action={canWrite && (
                <>
                  <Button type="button" onClick={() => setDoing({ kind: 'buy' })}>{t('ui.invest.firstBuy')}</Button>
                  <Link href="/settings/export" className={buttonVariants({ variant: 'outline' })}>{t('ui.invest.import')}</Link>
                </>
              )}
            />
          </Card>
        ) : (
          <>
            <Summary portfolio={portfolio} totals={totals} today={today} asking={asking} refresh={canWrite ? { busy, run: () => void refresh(stocks.filter(isHeld)) } : null} />
            <div className={styles.columns}>
              <div className={styles.side}>
                <HoldingList
                  stocks={stocks} selectedId={stock?.id ?? null} dayDate={dayDate} today={today} dateOf={dateOf} onOpen={open}
                  onBuy={canWrite ? () => setDoing({ kind: 'buy' }) : undefined} onAdd={canWrite ? () => setDoing({ kind: 'add' }) : undefined}
                />
                <Allocation stocks={stocks} onOpen={open} />
              </div>
              {desktop && detail && <div className={styles.detail}>{detail}</div>}
            </div>
          </>
        )}
        <StockSettings stocks={stocks} today={today} canWrite={canWrite} />
      </div>
      <Presence>{inSheet && (
        <Sheet
          open onOpenChange={(next) => { if (!next) open(null); }} title={stock.name || stock.symbol} footer={actions || undefined} className="inv-sheet"
          description={<>{stock.name && stock.name !== stock.symbol && stock.symbol} <StockTags stock={stock} /></>}
        >
          {detail}
          {dialogs}
        </Sheet>
      )}</Presence>
      {!inSheet && dialogs}
    </>
  );
}
const NONE: readonly Holding[] = [];
