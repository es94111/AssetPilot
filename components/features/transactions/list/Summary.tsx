'use client';

import { Keyboard } from 'lucide-react';
import type { ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, IconButton } from '@/components/ui/button';
import { Live } from '@/components/ui/Live';
import { Money } from '@/components/ui/Money';
import { useIsPhone } from './urlState';
import type { Totals } from './useTransactionList';

/** 全部符合條件的合計，不只已經讀進來的這幾筆。 */
export default function Summary({ of, totals, future, count, report, transfers, desktop, onHelp, onSelect }: {
  /** 篩選條件。換了條件時數字不亮。 */
  of: string; totals: Totals | null; count: number;
  /** 支出裡還沒到日期的部分，0 就不寫。 */
  future: number;
  /** 依報表分類篩選時，支出只算這個分類分到的金額。 */
  report: boolean;
  /** 只看轉帳時收支都是 0，改成一句說明。 */
  transfers: boolean; desktop: boolean; onHelp: () => void;
  /** 手機與平板用按鈕進入多選，電腦每一列都有勾選框。 */
  onSelect?: () => void;
}) {
  const { t } = useT();
  const phone = useIsPhone(); // 三格等寬，放不下時縮字；寬的畫面會自己換行
  const items: { label: string; value: ReactNode; note?: ReactNode }[] = totals ? [
    { label: t(report ? 'ui.tx.reportExpense' : 'ui.tx.expense'), value: <Live value={totals.expense} of={of} className={phone ? 'block' : undefined}><Money value={totals.expense} kind="expense" fit={phone} /></Live>, note: future > 0 && <>{t('ui.tx.futureIncluded')} <Money value={future} /></> },
    { label: t('ui.tx.income'), value: <Live value={totals.income} of={of} className={phone ? 'block' : undefined}><Money value={totals.income} kind="income" fit={phone} /></Live> },
    { label: t('ui.tx.net'), value: <Live value={totals.net} of={of} className={phone ? 'block' : undefined}><Money value={totals.net} sign="always" fit={phone} /></Live> },
  ] : [];
  return (
    <div className="tx-summary">
      {transfers ? <p className="type-body flex-1 text-text2">{t('ui.tx.transfersOnly')}</p> : (
        <dl aria-label={t('ui.tx.summary')} title={t('ui.tx.summaryNote')}>
          {items.map(({ label, value, note }) => <div key={label}><dt>{label}</dt><dd>{value}</dd>{note && <dd className="tx-summary-note">{note}</dd>}</div>)}
        </dl>
      )}
      <div className="tx-summary-side">
        <span className="tx-total" aria-live="polite">{t('ui.tx.count', { count: count.toLocaleString('zh-TW') })}</span>
        {onSelect && <Button type="button" variant="link" onClick={onSelect}>{t('ui.tx.select')}</Button>}
        {desktop && <IconButton label={t('ui.tx.keys.title')} aria-keyshortcuts="?" icon={<Keyboard strokeWidth={1.75} />} className="-my-1.5" onClick={onHelp} />}
      </div>
    </div>
  );
}
