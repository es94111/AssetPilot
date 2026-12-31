'use client';

import { memo } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { DateHeader } from '@/components/ui/DateHeader';
import { Money } from '@/components/ui/Money';
import { Checkbox } from './Checkbox';
import { shortDate } from './filters';
import { groupByDay, type ListProps } from './listProps';
import { Amount, AmountDetail, hasAmountDetail, Label, Labels, Marks } from './marks';
import { isTransfer, moneyKind, type Names, type Tx } from './model';

/**
 * 電腦版：依日期分組的表格，列高 52。
 * 用格線排欄位，寬度不夠時依序收起標籤、帳戶與分類；改了 display 的表格要自己補上 role，報讀軟體才認得。
 */
export default function TransactionTable({ rows, days, today, grouped, signed, nameOf, openId, selected, canWrite, onOpen, onToggle, onToggleAll }: ListProps) {
  const { t } = useT();
  const chosen = rows.filter((tx) => selected.has(tx.id)).length;
  return (
    <table role="table" className="tx-table" data-selectable={canWrite || undefined} aria-label={t('ui.tx.tableName')}>
      <thead role="rowgroup">
        <tr role="row" className="tx-head">
          {canWrite && (
            <th role="columnheader" className="tx-c-check">
              <Checkbox label={t('ui.tx.selectLoaded')} checked={chosen > 0 && chosen === rows.length} partial={chosen > 0 && chosen < rows.length} onChange={onToggleAll} />
            </th>
          )}
          <th role="columnheader">{t('ui.tx.item')}</th>
          <th role="columnheader" className="tx-c-category">{t('ui.tx.category')}</th>
          <th role="columnheader" className="tx-c-account">{t('ui.tx.account')}</th>
          <th role="columnheader" className="tx-c-tags">{t('ui.tx.tag')}</th>
          <th role="columnheader" className="tx-c-marks">{t('ui.tx.attachments')}</th>
          <th role="columnheader" className="tx-c-amount">{t('ui.tx.amount')}</th>
        </tr>
      </thead>
      {(grouped ? groupByDay(rows) : [{ date: '', rows }]).map((day) => (
        <tbody key={day.date} role="rowgroup">
          {day.date && (
            <tr role="row" className="tx-day" data-move={`day:${day.date}`}>
              <th role="rowheader" scope="rowgroup">
                <DateHeader level={2} date={day.date} today={today} className="static flex-1 bg-transparent px-0" />
                {!!days[day.date]?.expense && <span className="tx-day-total">{t('ui.tx.expense')} <Money value={days[day.date].expense} kind="expense" className="text-text2" /></span>}
              </th>
            </tr>
          )}
          {day.rows.map((tx) => (
            <TableRow
              key={tx.id} tx={tx} names={nameOf(tx)} today={today} showDate={!grouped} signed={signed} open={openId === tx.id} selected={selected.has(tx.id)}
              canWrite={canWrite} onOpen={onOpen} onToggle={onToggle}
            />
          ))}
        </tbody>
      ))}
    </table>
  );
}

type RowProps = {
  tx: Tx; names: Names; today: string; showDate: boolean; signed: boolean; open: boolean; selected: boolean; canWrite: boolean;
  onOpen: (id: string) => void; onToggle: (tx: Tx) => void;
};
const sameNames = (a: Names, b: Names) => a.title === b.title && a.category === b.category && a.detail === b.detail && a.account === b.account && a.color === b.color;

const TableRow = memo(function TableRow({ tx, names, today, showDate, signed, open, selected, canWrite, onOpen, onToggle }: RowProps) {
  const { t } = useT();
  const note = tx.note?.trim();
  return (
    <tr
      role="row" data-tx={tx.id} data-move={tx.id} data-version={tx.updatedAt} data-open={open || undefined} data-selected={selected || undefined}
      onClick={(event) => { if (!(event.target as Element).closest('button, a, label, input') && !window.getSelection()?.toString()) onOpen(tx.id); }}
    >
      {canWrite && <td role="cell" className="tx-c-check"><Checkbox label={t('ui.tx.selectOne', { name: names.title })} checked={selected} onChange={() => onToggle(tx)} /></td>}
      <td role="cell" className="tx-c-item">
        <CategoryIcon size="sm" name={isTransfer(tx) ? t('ui.tx.type.transfer') : names.category} parent={names.parent} color={names.color} kind={moneyKind(tx) === 'income' ? 'income' : 'expense'} />
        <span className="min-w-0 flex-1">
          <span className="tx-title">
            <button type="button" data-open-tx="" aria-expanded={open} onClick={() => onOpen(tx.id)}>{names.title}</button>
            <Labels tx={tx} today={today} />
          </span>
          <span className="tx-sub">
            {showDate && <span>{shortDate(tx.date, today)}</span>}
            <span className="tx-sub-more">{showDate && ' · '}{names.detail}</span>
            {/* 有自己的欄位時，次行只留轉帳的備註。 */}
            {names.sides && note && <span className="tx-sub-note">{showDate && ' · '}{note}</span>}
          </span>
        </span>
      </td>
      <td role="cell" className="tx-c-category">{names.category}</td>
      <td role="cell" className="tx-c-account">{!names.sides && names.account}</td>
      <td role="cell" className="tx-c-tags">{tx.tags?.slice(0, 2).map((tag) => <Label key={tag.id}>{tag.name}</Label>)}{(tx.tags?.length ?? 0) > 2 && <Label>{`+${tx.tags!.length - 2}`}</Label>}</td>
      <td role="cell" className="tx-c-marks"><Marks tx={tx} /></td>
      <td role="cell" className="tx-c-amount">
        <Amount tx={tx} signed={signed} />
        {hasAmountDetail(tx) && <span className="tx-amount-detail"><AmountDetail tx={tx} signed={signed} /></span>}
      </td>
    </tr>
  );
}, (before, after) => sameNames(before.names, after.names)
  && (['tx', 'today', 'showDate', 'signed', 'open', 'selected', 'canWrite', 'onOpen', 'onToggle'] as const).every((key) => before[key] === after[key]));
