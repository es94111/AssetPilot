'use client';

import { useMemo } from 'react';
import { Bars } from '@/components/charts';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { useShell } from '@/components/layout/ShellContext';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { Money } from '@/components/ui/Money';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useApiData } from '@/hooks/useApiData';
import { usePendingReload } from '@/hooks/usePendingReload';
import { useTransactionsChanged } from '@/hooks/useTransactionsChanged';
import { apiGetPersonal } from '@/lib/clientApi';
import { useHideAmounts } from '@/lib/displayPreferences';
import type { FullMoonInfoBoardData } from '@/types/api';
import { useActiveLedger } from '../ledgers/LedgerSwitcher';
import './board.css';
import { BoardTable } from './BoardTable';
import { buildBoard, KIND_NAMES, monthList, written, type Board } from './model';

// 年度月表一律是登入者本人的個人資料，切換到共享帳本時也不變。
async function loadBoard(): Promise<FullMoonInfoBoardData> {
  const { infoBoard } = await apiGetPersonal('/api/reports?include=infoBoard');
  return infoBoard;
}

export default function InfoBoardClient() {
  const { t } = useT();
  const { quickAdd } = useShell();
  const { ledgers, activeId } = useActiveLedger();
  const { data, error, reload } = useApiData(loadBoard);
  useTransactionsChanged(reload);
  const asking = usePendingReload(data?.pricesPending === true, data, reload);
  const board = useMemo(() => (data ? buildBoard(data, (group) => (KIND_NAMES[group] ? t(KIND_NAMES[group]) : group)) : null), [data, t]);
  const shared = ledgers.find(({ id }) => id === activeId)?.isPersonal === false;
  return (
    <div className="ib-page">
      <PageHeader title={t('ui.shell.nav.analysis')} />
      {error ? <LoadErrorState error={error} onRetry={reload} /> : !board ? (
        <Loading><Skeleton className="h-5 w-32" /><Skeleton className="mt-2 h-12 w-60 max-w-full" /><Skeleton className="mt-8 h-[32rem] w-full rounded-card" /></Loading>
      ) : !data!.hasRecordedData ? (
        <Card><EmptyState title={t('ui.board.empty')} hint={t('ui.board.emptyHint')} action={shared ? undefined : <Button type="button" onClick={() => quickAdd()}>{t('ui.home.welcome.add')}</Button>} /></Card>
      ) : <Content board={board} asking={asking} />}
    </div>
  );
}

function Content({ board, asking }: { board: Board; /** 伺服器還在查收盤價。 */ asking: boolean }) {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  const { income, expense, net, last, year, rough, missingRates, unpricedStocks } = board;
  const series = useMemo(() => [{ id: 'income', name: t('ui.chart.income'), color: 'var(--income)' }, { id: 'expense', name: t('ui.chart.expense'), color: 'var(--expense-chart)' }], [t]);
  const groups = useMemo(() => Array.from({ length: last + 1 }, (_, i) => ({
    id: String(i), label: t('ui.chart.month', { month: i + 1 }), title: t('ui.reports.when.monthOfYear', { year, month: i + 1 }), values: [income.values[i], expense.values[i]],
  })), [expense, income, last, t, year]);
  // 沒有算進總資產的說明，和首頁總資產的寫法相同。
  const left = [
    rough.length > 0 && t(asking ? 'ui.board.pricesPending' : 'ui.board.pricesMissing', { months: monthList(rough) }),
    missingRates.length > 0 && t('ui.home.netWorth.noRate', { currencies: missingRates.join('、') }),
    unpricedStocks > 0 && t('ui.home.netWorth.unpriced', { count: unpricedStocks }),
  ].filter((text) => typeof text === 'string');
  // 有的說明自己帶句號，接在一起時只留最後一個。
  const warning = left.map((text, i) => (i < left.length - 1 ? text.replace(/。$/, '') : text)).join('；');
  return (
    <>
      <div className="ib-hero">
        <section aria-labelledby="ib-net">
          <h2 id="ib-net" className="type-body text-text2">{t(net.total < 0 ? 'ui.board.overspent' : 'ui.board.saved', { year })}</h2>
          <p className="ib-net" data-testid="board-net"><Money value={Math.abs(net.total)} symbol fit /></p>
          <p className="type-row">{board.savingYear === null ? t('ui.board.noIncome') : net.total < 0 ? t('ui.board.spentMore') : t('ui.board.rate', { rate: written(board.savingYear) })}</p>
          <dl>
            <div><dt>{t(board.dividends > 0 ? 'ui.board.incomeWithDividends' : 'ui.chart.income')}</dt><dd><Money value={income.total} kind="income" /></dd></div>
            <div><dt>{t('ui.chart.expense')}</dt><dd><Money value={expense.total} kind="expense" /></dd></div>
          </dl>
          <p className="type-sub text-text2">{t('ui.board.personal')}</p>
        </section>
        <Card aria-labelledby="ib-chart">
          <CardHeader id="ib-chart" title={t('ui.board.chart')} />
          <Bars series={series} groups={groups} hidden={hidden} height={168} extra={{ name: t('ui.chart.net'), of: ([a, b]) => (typeof a === 'number' ? a - (b ?? 0) : null) }} />
        </Card>
      </div>
      <BoardTable
        title={t('ui.board.flow')} note={board.dividends > 0 ? t('ui.board.dividendNote') : undefined} label={t('ui.board.flowLabel', { year })} last={last} totalName={t('ui.chart.total')} ratioName={t('ui.chart.share')}
        entries={[
          { kind: 'section', line: income, name: t('ui.chart.income'), income: true }, { kind: 'section', line: expense, name: t('ui.chart.expense') },
          { kind: 'result', line: net, name: t('ui.chart.net') }, { kind: 'ratio', id: 'saving', name: t('ui.board.savingRate'), values: board.saving, total: board.savingYear },
        ]}
      />
      <BoardTable
        title={t('ui.board.stock')} note={t('ui.board.stockNote')} rough={rough}
        warning={warning || undefined} label={t('ui.board.stockLabel', { year })} last={last} totalName={t('ui.board.yearChange')} ratioName={t('ui.board.yearRatio')}
        entries={[
          { kind: 'section', line: board.asset, name: t('ui.board.asset') }, { kind: 'section', line: board.debt, name: t('ui.board.debt') },
          { kind: 'result', line: board.worth, name: t('ui.home.netWorth.title') }, { kind: 'ratio', id: 'growth', name: t('ui.board.growth'), values: board.growth, total: null },
        ]}
      />
    </>
  );
}
