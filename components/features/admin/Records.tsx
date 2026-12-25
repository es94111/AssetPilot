'use client';

import { SlidersHorizontal } from 'lucide-react';
import { useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useIsPhone } from '@/components/features/transactions/list/urlState';
import { Button } from '@/components/ui/button';
import { EmptyState } from '@/components/ui/EmptyState';
import { Row } from '@/components/ui/Row';
import { Sheet } from '@/components/ui/Sheet';
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table';

export interface Column<T> { head: string; cell: (row: T) => ReactNode }
interface Selection<T> { has: (row: T) => boolean; can: (row: T) => boolean; toggle: (rows: T[], on: boolean) => void; label: (row: T) => string }

/** 一次先放 50 列，兩百位使用者、五百筆紀錄也不會一次全部建立。 */
export const PAGE = 50;

/**
 * 紀錄的清單：手機一筆兩行，平板以上是表格，放不下時表格自己橫向捲動。
 * 按任何一列都打開完整內容，表格裡被省略的文字在那裡看得到。
 */
export function Records<T>({ label, rows, columns, keyOf, line, onOpen, selection, empty, busy }: {
  label: string; rows: readonly T[]; columns: Column<T>[]; keyOf: (row: T) => string;
  line: (row: T) => { title: ReactNode; detail?: ReactNode; aside?: ReactNode };
  onOpen: (row: T) => void; selection?: Selection<T>; empty: { title: string; hint?: string; action?: ReactNode }; busy?: boolean;
}) {
  const { t } = useT();
  const phone = useIsPhone();
  if (!rows.length) return <EmptyState compact {...empty} />;
  const tick = (row: T) => selection && (
    <label className="ad-tick">
      <input type="checkbox" data-ui="" aria-label={selection.label(row)} disabled={!selection.can(row)} checked={selection.has(row)} onChange={(event) => selection.toggle([row], event.target.checked)} />
    </label>
  );
  if (phone) {
    return (
      <ul aria-label={label} aria-busy={busy} data-dim={busy ? '' : undefined}>
        {rows.map((row) => {
          const { title, detail, aside } = line(row);
          return (
            <li key={keyOf(row)} className="flex items-stretch">
              {selection && <span className="ps-1">{tick(row)}</span>}
              <Row className={selection ? 'min-w-0 flex-1 ps-1' : 'min-w-0 flex-1'} title={title} detail={detail} amount={aside && <span className="type-sub">{aside}</span>} onClick={() => onOpen(row)} />
            </li>
          );
        })}
      </ul>
    );
  }
  const able = selection ? rows.filter(selection.can) : [];
  const chosen = selection ? able.filter(selection.has).length : 0;
  return (
    <div className="ad-table px-1 desktop:px-3" data-dim={busy ? '' : undefined} aria-busy={busy}>
      <Table scrollLabel={label}>
        <TableHeader className="bg-transparent">
          <TableRow className="hover:bg-transparent">
            {columns.map((column) => <TableHead key={column.head}>{column.head}</TableHead>)}
            {selection && (
              <TableHead className="w-12 p-0">
                <label className="ad-tick">
                  <input
                    type="checkbox" data-ui="" aria-label={t('ui.admin.records.pickShown', { count: able.length })} disabled={!able.length} checked={chosen > 0 && chosen === able.length}
                    ref={(input) => { if (input) input.indeterminate = chosen > 0 && chosen < able.length; }} onChange={(event) => selection.toggle(able, event.target.checked)}
                  />
                </label>
              </TableHead>
            )}
          </TableRow>
        </TableHeader>
        <TableBody>
          {rows.map((row) => (
            <TableRow key={keyOf(row)} data-state={selection?.has(row) ? 'selected' : undefined}>
              {columns.map((column, index) => (
                <TableCell key={column.head}>{index ? <span>{column.cell(row)}</span> : <button type="button" className="cursor-pointer rounded-tag text-start font-medium" onClick={() => onOpen(row)}>{column.cell(row)}</button>}</TableCell>
              ))}
              {selection && <TableCell className="p-0">{tick(row)}</TableCell>}
            </TableRow>
          ))}
        </TableBody>
      </Table>
    </div>
  );
}

/** 清單下面：現在看到幾筆，按了再多看 50 筆。 */
export function More({ shown, total, onMore, unit }: { shown: number; total: number; onMore: () => void; unit: 'records' | 'users' }) {
  const { t } = useT();
  if (total <= PAGE) return null;
  return (
    <div className="flex flex-wrap items-center justify-between gap-2 border-t border-line px-4 py-2 desktop:px-6">
      <p className="type-sub text-text2" role="status">{t(`ui.admin.records.${unit}Shown`, { shown: Math.min(shown, total).toLocaleString('zh-TW'), total: total.toLocaleString('zh-TW') })}</p>
      {shown < total && <Button type="button" variant="ghost" onClick={onMore}>{t('ui.admin.records.more', { count: Math.min(PAGE, total - shown) })}</Button>}
    </div>
  );
}

/** 篩選的欄位：手機收成一顆按鈕，從底部打開；平板以上直接排成一列。 */
export function Filters({ count, onClear, children, result }: { /** 用了幾個條件。 */ count: number; onClear: () => void; children: ReactNode; result: string }) {
  const { t } = useT();
  const phone = useIsPhone();
  const [open, setOpen] = useState(false);
  const clear = count > 0 && <Button type="button" variant="ghost" onClick={onClear}>{t('ui.admin.records.clear')}</Button>;
  if (!phone) {
    return (
      <div className="px-4 desktop:px-6">
        <div className="ad-filters">{children}</div>
        <div className="mt-2 flex min-h-11 flex-wrap items-center gap-2"><p role="status" className="type-body text-text2">{result}</p>{clear}</div>
      </div>
    );
  }
  return (
    <div className="flex flex-wrap items-center gap-2 px-4">
      <Button type="button" variant={count ? 'secondary' : 'outline'} aria-haspopup="dialog" onClick={() => setOpen(true)}><SlidersHorizontal aria-hidden="true" strokeWidth={1.75} />{t(count ? 'ui.admin.records.filtersOn' : 'ui.admin.records.filters', { count })}</Button>
      <p role="status" className="type-body text-text2">{result}</p>
      <Sheet open={open} onOpenChange={setOpen} title={t('ui.admin.records.filters')} footer={<>{clear}<Button type="button" onClick={() => setOpen(false)}>{t('ui.admin.records.see')}</Button></>}>
        <div className="grid gap-4">{children}</div>
      </Sheet>
    </div>
  );
}
