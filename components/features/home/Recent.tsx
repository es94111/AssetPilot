'use client';

import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { useShell } from '@/components/layout/ShellContext';
import { Button } from '@/components/ui/button';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { EmptyState } from '@/components/ui/EmptyState';
import { Money } from '@/components/ui/Money';
import { Row } from '@/components/ui/Row';
import { SkeletonRows } from '@/components/ui/Skeleton';
import type { HomeData, HomeTransaction } from '@/types/api';
import { useDayName } from './format';
import styles from './home.module.css';
import { monthRange, transactionHref } from './links';
import { ModuleCard } from './ModuleShell';

/** 最近交易。手機三筆，其他五筆。 */
export function Recent({ home, month, count }: { home: HomeData | null; month: string; count: number }) {
  const { t } = useT();
  const { canWrite } = useActiveLedger();
  const { quickAdd } = useShell();
  const range = month ? monthRange(month) : null;
  // 看本月時不帶篩選，按下去就是平常的交易頁；看其他月份才帶那個月。
  const href = !range || !home || home.current ? '/finance/transactions' : `/finance/transactions?dateFrom=${range.from}&dateTo=${range.to}`;
  return (
    <ModuleCard id="recent" title={t('ui.home.recent.title')} link={{ href, label: t('ui.home.recent.all') }} padded={false}>
      {!home ? <div className={`pb-2 ${styles.rows}`} data-wait=""><SkeletonRows count={count} /></div> : home.recent.length ? (
        <ul className={`@container pb-2 ${styles.rows}`}>
          {home.recent.slice(0, count).map((item) => <li key={item.id}><Transaction item={item} today={home.today} href={transactionHref(item.id, home.current ? null : month)} /></li>)}
        </ul>
      ) : (
        <EmptyState
          compact
          title={t(home.current ? 'ui.home.recent.empty' : 'ui.home.recent.emptyPast')}
          action={home.current && canWrite ? <Button type="button" variant="outline" onClick={() => quickAdd()}>{t('ui.shell.add')}</Button> : undefined}
        />
      )}
    </ModuleCard>
  );
}

function Transaction({ item, today, href }: { item: HomeTransaction; today: string; href: string }) {
  const { t } = useT();
  const dayName = useDayName();
  const kind = item.type === 'income' ? 'income' : 'expense';
  const category = item.categoryName || t('ui.home.uncategorized');
  const title = item.note?.trim() || category;
  const foreign = item.currency && item.currency !== 'TWD' && Number(item.original_amount) > 0;
  const original = foreign ? <Money value={item.original_amount} currency={item.currency!} kind={kind} className="text-text2" /> : null;
  const day = <time dateTime={item.date}>{dayName(item.date, today)}</time>;
  return (
    <Row
      href={href}
      icon={<CategoryIcon name={item.categoryName ?? ''} parent={item.parentCategoryName} color={item.categoryColor} kind={kind} />}
      title={title}
      detail={[title === category ? null : category, item.accountName].filter(Boolean).join(' · ')}
      // 寬的卡片把日期放成一欄，窄的放在金額下面。
      amount={<span className="flex items-baseline justify-end gap-6"><span className="type-sub hidden text-text2 @[34rem]:inline">{day}</span><Money value={item.amount} kind={kind} className="@[34rem]:min-w-28" /></span>}
      amountDetail={<>{original}{original && <span className="@[34rem]:hidden"> · </span>}<span className="@[34rem]:hidden">{day}</span></>}
    />
  );
}
