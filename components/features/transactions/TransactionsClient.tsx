'use client';

import { Download } from 'lucide-react';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { useShell } from '@/components/layout/ShellContext';
import { Button } from '@/components/ui/button';
import { Presence } from '@/components/ui/Presence';
import { useToast } from '@/components/ui/Toast';
import { todayInUserTz } from '@/lib/userTime';
import TransactionForm from './form/LazyTransactionForm';
import DetailPanel from './list/DetailPanel';
import { downloadCsv, transactionsCsv } from './list/exportCsv';
import FilterBar from './list/FilterBar';
import { EMPTY_FILTERS, futureExpense, isFiltered, isOnlyMonth, monthOf, previousMonth } from './list/filters';
import ListContent from './list/ListContent';
import { createNamer, findRow, type Tx } from './list/model';
import OfflineItems from './list/OfflineItems';
import SelectionBar from './list/SelectionBar';
import ShortcutHelp from './list/ShortcutHelp';
import Summary from './list/Summary';
import './list/tx.css';
import { useFilters, useIsDesktop, useOpenTransaction } from './list/urlState';
import { focusRow, useListKeys } from './list/useListKeys';
import { useMeta } from './list/useMeta';
import { useSelection } from './list/useSelection';
import { fetchWhole, StillChanging, useTransactionList } from './list/useTransactionList';

/** 從明細打開的表單：編輯那一筆，或照著再記一筆。 */
type FormState = { open: boolean; mode: 'create' | 'edit'; transaction?: Tx };

/** 交易頁：把清單、篩選、批次、明細（list/）和表單（form/）組在一起，細節都在各自的檔案。 */
export default function TransactionsClient() {
  const { t } = useT();
  const show = useToast();
  const { quickAdd } = useShell();
  const { canWrite, timezone } = useActiveLedger();
  const desktop = useIsDesktop();
  const today = todayInUserTz(timezone);

  const detail = useOpenTransaction(desktop);
  const { filters, filterKey, setFilters } = useFilters(today, detail.forget);
  const list = useTransactionList(filterKey);
  const meta = useMeta();
  // 換月份、刪除、取消選取後，剛才按的東西會消失。等清單讀好再把焦點放過去，用鍵盤才接得下去。
  // lost：焦點真的不見了才放，人已經去別的地方時不搶。
  const toList = useRef<'always' | 'lost' | null>(null);
  const selection = useSelection(filters, filterKey, list, (count) => { toList.current = 'lost'; show(t('ui.tx.batch.gone', { count }), 'info'); });
  const [form, setForm] = useState<FormState>({ open: false, mode: 'edit' });
  const [help, setHelp] = useState(false);
  const [exporting, setExporting] = useState(false);

  const nameOf = useMemo(() => createNamer(meta, {
    transfer: t('ui.tx.type.transfer'), uncategorized: t('ui.tx.uncategorized'), noAccount: t('ui.tx.noAccount'),
  }), [meta, t]);

  const rows = useMemo(() => list.data?.rows ?? [], [list.data]);
  const ids = useMemo(() => rows.map((tx) => tx.id), [rows]);
  const { open, close } = detail;
  const openRow = findRow(rows, detail.openId);
  const openId = openRow?.id ?? detail.openId;
  const at = openId ? ids.indexOf(openId) : -1;
  const step = (offset: number) => {
    const id = at < 0 ? undefined : ids[at + offset];
    return id ? () => { open(id); document.querySelector(`[data-tx="${CSS.escape(id)}"]`)?.scrollIntoView({ block: 'nearest' }); } : null;
  };

  // 讀不到最新內容時先不給批次操作，免得改到已經不同的資料。
  const canBatch = canWrite && !list.error && !list.stale && meta !== null;
  const showBar = canBatch && (selection.selecting || selection.selected.size > 0);
  const { toggle, toggleAll, clear } = selection;
  const latestRows = useRef(rows);
  latestRows.current = rows;
  useListKeys({
    ids, openId, open, close, help: () => setHelp(true),
    toggle: (id) => { const tx = rows.find((row) => row.id === id); if (tx && canBatch) toggle(tx); },
    clearSelection: selection.selected.size > 0 ? clear : null,
  });

  async function exportRows() {
    if (!meta) return;
    setExporting(true);
    try {
      downloadCsv(transactionsCsv(await fetchWhole(filters), meta), `transactions-${today}.csv`);
    } catch (error) {
      show(error instanceof TypeError ? t('ui.tx.noConnection') : error instanceof StillChanging ? t('ui.tx.exportChanging') : (error as Error).message, 'error');
    }
    setExporting(false);
  }

  const seePreviousMonth = () => { toList.current = 'always'; setFilters(previousMonth(monthOf(filters))); };
  useEffect(() => {
    if (!toList.current || list.stale || list.loading) return;
    if (toList.current === 'always' || document.activeElement === document.body) focusRow(null);
    toList.current = null;
  }, [list.stale, list.loading, showBar]);
  const clearSelection = () => { toList.current = 'lost'; clear(); };

  const deleted = (tx: Tx) => { toList.current = 'lost'; selection.drop([tx.id, tx.linkedId ?? '']); close(); focusRow(null); };
  const shared = { today, nameOf, openId, selected: selection.selected, canWrite: canBatch, onOpen: open, onToggle: toggle, signed: !!filters.accountId, onToggleAll: useCallback(() => toggleAll(latestRows.current), [toggleAll]) };

  return (
    <div className="tx-page" data-panel={(desktop && openId) || undefined} data-bar={showBar || undefined}>
      <PageHeader
        title={t('ui.tx.title')}
        actions={(
          <Button type="button" variant="outline" loading={exporting} disabled={!list.data?.total || !meta} title={t('ui.tx.exportHint')} onClick={exportRows}>
            <Download strokeWidth={1.75} aria-hidden="true" />{t('ui.tx.export')}
          </Button>
        )}
      />
      <FilterBar filters={filters} meta={meta} today={today} onChange={setFilters} />
      {list.data && !list.stale && list.data.total > 0 && (
        <Summary
          of={filterKey} totals={list.data.totals} future={futureExpense(filters, today, rows, list.data.total, list.data.days)} count={list.data.total} desktop={desktop} onHelp={() => setHelp(true)}
          report={list.data.rows.some((tx) => tx.reportCategoryAmount != null)}
          transfers={filters.type === 'transfer'}
          onSelect={!desktop && canBatch && !showBar ? selection.start : undefined}
        />
      )}
      <OfflineItems meta={meta} today={today} />
      <ListContent
        {...shared} list={list} desktop={desktop} selecting={selection.selecting} grouped={!filters.sort || filters.sort === 'date_asc'}
        month={monthOf(filters)} onlyMonth={isOnlyMonth(filters)} filtered={isFiltered(filters)} dated={!!(filters.dateFrom || filters.dateTo)}
        onPreviousMonth={seePreviousMonth} onAllDates={() => setFilters({ dateFrom: '', dateTo: '' })} onClearFilters={() => setFilters(EMPTY_FILTERS)} onAdd={() => quickAdd()}
      />
      {showBar && (
        <SelectionBar
          selected={selection.selected} total={list.data?.total ?? 0} meta={meta} nameOf={nameOf} today={today}
          onSelectAll={selection.selectAll} isCurrent={selection.isCurrent} onDrop={selection.drop} onClear={clearSelection}
        />
      )}
      <Presence swap>{openId && (
        <DetailPanel
          id={openId} row={openRow} meta={meta} nameOf={nameOf} today={today} canWrite={canWrite} desktop={desktop}
          onClose={() => { close(); if (desktop) focusRow(openId); }} onPrevious={step(-1)} onNext={step(1)} onOpen={open}
          onEdit={(tx) => setForm({ open: true, mode: 'edit', transaction: tx })}
          onRepeat={(tx) => setForm({ open: true, mode: 'create', transaction: tx })}
          onDeleted={deleted}
        >
          <TransactionForm
            open={form.open} mode={form.mode} initial={{ transaction: form.transaction }}
            onClose={() => setForm((current) => ({ ...current, open: false }))} onDeleted={() => { if (form.transaction) deleted(form.transaction); }}
          />
        </DetailPanel>
      )}</Presence>
      <Presence>{help && <ShortcutHelp onClose={() => setHelp(false)} />}</Presence>
    </div>
  );
}
