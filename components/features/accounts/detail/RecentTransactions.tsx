'use client';

import { ChevronRight } from 'lucide-react';
import Link from 'next/link';
import { useMemo } from 'react';
import { ErrorState } from '@/components/ui/AsyncState';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { Money } from '@/components/ui/Money';
import { Row } from '@/components/ui/Row';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { useDayName } from '../../home/format';
import { useHomeData } from '../../home/useHomeData';
import { createNamer, isTransfer, type Category, type Tx } from '../../transactions/list/model';
import type { Account } from '../model';
import { useWords } from '../words';
import { Section } from './Section';

const COUNT = 5;

/** 這個帳戶最近的五筆。「看全部」是交易頁，只看這個帳戶、全部日期。 */
export function RecentTransactions({ account, accounts, today }: { account: Account; accounts: Account[]; today: string }) {
  const { t } = useWords();
  const dayName = useDayName();
  const id = encodeURIComponent(account.id);
  const list = useHomeData<{ data?: Tx[]; items?: Tx[]; total: number }>(`/api/transactions?page=1&limit=${COUNT}&mergeTransfers=1&accountId=${id}`);
  const categories = useHomeData<Category[]>('/api/categories');
  const nameOf = useMemo(() => createNamer(categories.data && { accounts, categories: categories.data, tags: [] }, {
    transfer: t('ui.tx.type.transfer'), uncategorized: t('ui.tx.uncategorized'), noAccount: t('ui.tx.noAccount'),
  }), [accounts, categories.data, t]);
  const rows = list.data?.items ?? list.data?.data ?? [];
  const all = `/finance/transactions?accountId=${id}`;
  const link = rows.length > 0 && <Link href={all} className="acct-more">{t('ui.accounts.recent.all')}<ChevronRight aria-hidden="true" className="size-4" /></Link>;
  return (
    <Section title={t('ui.home.recent.title')} link={link}>
      {!list.data ? (list.error ? <ErrorState className="px-0 py-4" error={list.error} onRetry={list.reload} /> : <div className="-mx-4"><SkeletonRows count={3} /></div>)
        : rows.length === 0 ? <p className="type-body text-text2">{t('ui.accounts.recent.empty')}</p> : (
          <ul className="acct-recent">
            {rows.map((tx) => {
              const names = nameOf(tx);
              const incoming = tx.type === 'income' || tx.type === 'transfer_in';
              // 用帳戶的幣別寫。交易的幣別和帳戶不同時，伺服器是用台幣換算的，這裡就寫台幣。
              const own = account.currency !== 'TWD' && tx.currency === account.currency;
              const value = Math.abs(Number(own ? tx.originalAmount : tx.amount));
              return (
                <li key={tx.id}>
                  <Row
                    href={`${all}&tx=${encodeURIComponent(tx.id)}`}
                    icon={<CategoryIcon name={isTransfer(tx) ? t('ui.tx.type.transfer') : names.category} parent={names.parent} color={names.color} kind={tx.type === 'income' ? 'income' : 'expense'} />}
                    title={names.title}
                    detail={[dayName(tx.date, today), names.category !== names.title && names.category].filter(Boolean).join(' · ')}
                    amount={<Money value={incoming ? value : -value} sign={incoming ? 'always' : 'auto'} currency={own ? account.currency : 'TWD'} className={isTransfer(tx) ? 'text-text2' : incoming ? 'text-income' : undefined} />}
                  />
                </li>
              );
            })}
          </ul>
        )}
    </Section>
  );
}
