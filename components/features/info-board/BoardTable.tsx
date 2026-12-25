'use client';

import { ChevronDown } from 'lucide-react';
import { Fragment, useLayoutEffect, useRef, useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Money } from '@/components/ui/Money';
import { TableScrollArea } from '@/components/ui/table';
import { written, type Line, type Values } from './model';

export type Entry =
  | { kind: 'section'; line: Line; name: string; income?: boolean }
  | { kind: 'result'; line: Line; name: string }
  | { kind: 'ratio'; id: string; name: string; values: Values; total: number | null };

/** 一張年度表：第一欄固定，十二個月加合計。父分類可以展開；窄的畫面左右滑，一打開就停在最近的月份。 */
export function BoardTable({ title, note, warning, rough, label, last, totalName, ratioName, entries }: {
  title: string; note?: string; /** 數字不完整時的說明，會朗讀。 */ warning?: string; /** 不完整的月份，1 月是 0，月份後面加上＊。 */ rough?: readonly number[]; /** 報讀軟體用的名稱。 */ label: string; last: number; totalName: string; ratioName: string; entries: Entry[];
}) {
  const { t } = useT();
  const box = useRef<HTMLDivElement>(null);
  const [open, setOpen] = useState<ReadonlySet<string>>(new Set());
  const groups = entries.flatMap((entry) => (entry.kind === 'section' ? entry.line.children.filter(({ children }) => children.length > 0).map(({ id }) => id) : []));
  const all = groups.length > 0 && groups.every((id) => open.has(id));
  const toggle = (id: string) => setOpen((old) => { const next = new Set(old); if (!next.delete(id)) next.add(id); return next; });
  useLayoutEffect(() => {
    const area = box.current?.querySelector<HTMLElement>('[data-board-scroll]'), table = area?.querySelector('table');
    if (!area || !table) return;
    const place = () => {
      const month = area.querySelector<HTMLElement>(`[data-month="${last}"]`)!;
      // 寬的畫面多半只差一點就放得下，已經有大半年時直接看到合計。
      area.scrollLeft = area.clientWidth > 640 && last > 5 ? area.scrollWidth : month.offsetLeft + month.offsetWidth - area.clientWidth;
    };
    // 字型載入、視窗縮放都會改變欄寬，要重新對準；自己動過以後就不再移動。
    const observer = new ResizeObserver(place);
    observer.observe(table);
    observer.observe(area);
    const stop = () => observer.disconnect();
    const touched = ['pointerdown', 'wheel', 'keydown'] as const;
    for (const type of touched) area.addEventListener(type, stop, { passive: true });
    return () => { stop(); for (const type of touched) area.removeEventListener(type, stop); };
  }, [last]);

  const cells = (values: Values, show: (value: number) => ReactNode) => values.map((value, i) => <td key={i} data-now={i === last || undefined}>{value === null ? null : show(value)}</td>);
  const money = (value: number) => (value === 0 ? null : <Money value={value} />);
  const row = (line: Line, level: 1 | 2): ReactNode => (
    <Fragment key={line.id}>
      <tr data-level={level}>
        <th scope="row">
          {line.children.length > 0
            ? <button type="button" aria-expanded={open.has(line.id)} onClick={() => toggle(line.id)}><ChevronDown aria-hidden="true" /><span>{line.name}</span></button>
            : <span>{line.name}{line.detail && <small>{line.detail}</small>}</span>}
        </th>
        {cells(line.values, money)}
        <td className="ib-total"><Money value={line.total} /></td><td>{written(line.ratio)}</td>
      </tr>
      {open.has(line.id) && line.children.map((child) => row(child, 2))}
    </Fragment>
  );
  return (
    <Card padded={false} className="ib-card">
      <header>
        <div><h2 className="type-section">{title}</h2>{note && <p className="type-sub text-text2">{note}</p>}{rough && <p role="status" className="type-sub text-text2">{warning}</p>}</div>
        {groups.length > 0 && <Button type="button" variant="ghost" onClick={() => setOpen(all ? new Set() : new Set(groups))}>{t(all ? 'ui.board.collapse' : 'ui.board.expand')}</Button>}
      </header>
      <div ref={box}>
        <TableScrollArea label={label} data-board-scroll="">
          <table className="ib-table" aria-label={label}>
            <thead>
              <tr>
                <th scope="col">{t('ui.chart.item')}</th>
                {Array.from({ length: 12 }, (_, i) => <th key={i} scope="col" data-month={i} data-now={i === last || undefined}>{t('ui.chart.month', { month: i + 1 })}{rough?.includes(i) && '＊'}</th>)}
                <th scope="col">{totalName}</th><th scope="col">{ratioName}</th>
              </tr>
            </thead>
            {entries.map((entry) => {
              if (entry.kind === 'section') {
                return (
                  <tbody key={entry.line.id}>
                    <tr data-level="0" data-income={entry.income || undefined}>
                      <th scope="row">{entry.name}</th>{cells(entry.line.values, (value) => <Money value={value} />)}
                      <td className="ib-total"><Money value={entry.line.total} /></td><td>{written(entry.line.ratio)}</td>
                    </tr>
                    {entry.line.children.map((line) => row(line, 1))}
                  </tbody>
                );
              }
              const ratio = entry.kind === 'ratio';
              return (
                <tbody key={ratio ? entry.id : entry.line.id} className="ib-result">
                  <tr data-level="0">
                    <th scope="row">{entry.name}</th>
                    {ratio ? cells(entry.values, written) : cells(entry.line.values, (value) => <Money value={value} />)}
                    <td className="ib-total">{ratio ? entry.total !== null && written(entry.total) : <Money value={entry.line.total} />}</td>
                    <td>{!ratio && entry.line.ratio !== null && written(entry.line.ratio)}</td>
                  </tr>
                </tbody>
              );
            })}
          </table>
        </TableScrollArea>
      </div>
    </Card>
  );
}
