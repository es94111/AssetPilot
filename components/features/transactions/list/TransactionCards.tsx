'use client';

import { memo } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Card } from '@/components/ui/Card';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { DateHeader } from '@/components/ui/DateHeader';
import { Row } from '@/components/ui/Row';
import { cn } from '@/lib/utils';
import { shortDate } from './filters';
import { groupByDay, type ListProps } from './listProps';
import { Amount, AmountDetail, hasAmountDetail, Labels, Marks } from './marks';
import { isTransfer, moneyKind, type Names, type Tx } from './model';

/** 手機與平板：一天一張卡，一筆 64 高。多選時整列都是勾選。 */
export default function TransactionCards({ rows, days, today, grouped, signed, nameOf, openId, selected, selecting, onOpen, onToggle }: ListProps & { selecting: boolean }) {
  return (
    <div className="tx-cards">
      {(grouped ? groupByDay(rows) : [{ date: '', rows }]).map((day) => (
        <section key={day.date} data-move={`day:${day.date}`}>
          {day.date && <DateHeader level={2} date={day.date} today={today} total={days[day.date]?.expense ? -days[day.date].expense : undefined} className="tx-card-day" />}
          <Card padded={false}>
            <ul>
              {day.rows.map((tx) => (
                <CardRow
                  key={tx.id} tx={tx} names={nameOf(tx)} today={today} showDate={!grouped} signed={signed} open={openId === tx.id} selecting={selecting} selected={selected.has(tx.id)}
                  onOpen={onOpen} onToggle={onToggle}
                />
              ))}
            </ul>
          </Card>
        </section>
      ))}
    </div>
  );
}

const CardRow = memo(function CardRow({ tx, names, today, showDate, signed, open, selecting, selected, onOpen, onToggle }: {
  tx: Tx; names: Names; today: string; showDate: boolean; signed: boolean; open: boolean; selecting: boolean; selected: boolean; onOpen: (id: string) => void; onToggle: (tx: Tx) => void;
}) {
  const { t } = useT();
  const detail = [showDate && shortDate(tx.date, today), names.detail].filter(Boolean).join(' · ');
  return (
    <li data-tx={tx.id} data-move={tx.id} data-version={tx.updatedAt}>
      <Row
        icon={selecting
          ? <span aria-hidden="true" className={cn('tx-pick', selected && 'is-on')} />
          : <CategoryIcon name={isTransfer(tx) ? t('ui.tx.type.transfer') : names.category} parent={names.parent} color={names.color} kind={moneyKind(tx) === 'income' ? 'income' : 'expense'} />}
        title={<span className="tx-card-title">{names.title}<Labels tx={tx} today={today} /></span>}
        detail={detail}
        amount={<Amount tx={tx} signed={signed} />}
        amountDetail={(hasAmountDetail(tx) || tx.linkedInvoice || !!tx.attachmentCount) && <span className="tx-card-marks"><Marks tx={tx} /><AmountDetail tx={tx} signed={signed} /></span>}
        selected={selecting ? selected : open || undefined}
        onClick={() => (selecting ? onToggle(tx) : onOpen(tx.id))}
      />
    </li>
  );
}, (before, after) => before.names.title === after.names.title && before.names.category === after.names.category && before.names.detail === after.names.detail
  && (['tx', 'today', 'showDate', 'signed', 'open', 'selecting', 'selected', 'onOpen', 'onToggle'] as const).every((key) => before[key] === after[key]));
