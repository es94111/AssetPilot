'use client';

import { Button } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import Disclosure from '@/components/ui/Disclosure';
import { Live } from '@/components/ui/Live';
import { Money } from '@/components/ui/Money';
import { Row } from '@/components/ui/Row';
import { AccountIcon } from '../AccountIcon';
import { closingOf, debtOf, hasNoRate, isCard, shortDate, type Account, type Group, type Rates } from '../model';
import { useWords } from '../words';

interface Shared { today: string; openId: string | null; canWrite: boolean; rates: Rates['rates']; onOpen: (id: string) => void; /** 檢視者沒有。 */ onRepay?: () => void }

/** 一組帳戶一張卡，一個帳戶一列。 */
export function AccountGroup({ group, ...shared }: Shared & { group: Group }) {
  const { t, say } = useWords();
  const title = t(`ui.accounts.group.${group.id}`);
  const list = <ul className="acct-rows">{group.accounts.map((account) => <li key={account.id} data-account={account.id} data-move={account.id} data-version={account.updatedAt}><AccountRow account={account} {...shared} /></li>)}</ul>;
  if (group.id === 'inactive') {
    // 停用的卡片還有欠款時，收起來也要看得到。
    const owes = group.total < 0 && ` · ${t('ui.accounts.owedTotal')} ${say(-group.total)}`;
    return (
      <Disclosure title={title} hint={<>{t('ui.accounts.count', { count: group.accounts.length })}{owes}</>} className="acct-inactive" open={group.accounts.some(({ id }) => id === shared.openId) || undefined}>
        {list}
      </Disclosure>
    );
  }
  return (
    <Card padded={false} aria-labelledby={`acct-${group.id}`} data-account-group={group.id} data-move={`group:${group.id}`}>
      <CardHeader
        id={`acct-${group.id}`} title={title} className="acct-card-head"
        action={(
          <span className="ms-auto flex flex-wrap items-center justify-end gap-3">
            {/* 只有一個帳戶時，小計就是那一列的數字，不用寫兩次。 */}
            {group.accounts.length > 1 && (
              <span className="flex flex-wrap items-baseline justify-end gap-x-1.5">
                <span className="type-sub text-text2">{t(group.id === 'cards' ? 'ui.accounts.owedTotal' : 'ui.accounts.subtotal')}</span>
                <Money value={group.id === 'cards' ? Math.abs(group.total) : group.total} className="type-amount-row" />
              </span>
            )}
            {group.id === 'cards' && shared.onRepay && <Button type="button" variant="outline" size="sm" className="-my-2" aria-label={t('features.accounts.repayment.title')} onClick={shared.onRepay}>{t('ui.accounts.repay.button')}</Button>}
          </span>
        )}
      />
      {list}
    </Card>
  );
}

function AccountRow({ account, today, openId, canWrite, rates, onOpen }: Shared & { account: Account }) {
  const { t, kindName } = useWords();
  const noRate = hasNoRate(account, rates);
  const foreign = account.currency !== 'TWD';
  const excluded = account.excludeFromTotal && t('ui.accounts.excluded');
  const card = isCard(account);
  const detail = card
    ? <CardDetail account={account} today={today} canWrite={canWrite} excluded={excluded || ''} />
    : [kindName(account.category), excluded].filter(Boolean).join(' · ');
  const under = card && <span className="block">{t(debtOf(account) > 0 ? 'ui.accounts.owed' : account.balance > 0 ? 'ui.accounts.prepaid' : 'ui.accounts.noDebt')}</span>;
  return (
    <Row
      icon={<AccountIcon category={account.category} />}
      title={account.name}
      detail={detail}
      amount={<Live value={account.balance} of={account.id}><Money value={card ? Math.abs(account.balance) : account.balance} currency={account.currency} /></Live>}
      amountDetail={(card || foreign) && (
        <>
          {under}
          {foreign && (noRate
            ? <span className="block text-warn">{t('ui.accounts.noRate')}</span>
            : <span className="block">{t('ui.accounts.about')} <Money value={card ? Math.abs(account.twdAccumulated) : account.twdAccumulated} /></span>)}
        </>
      )}
      selected={openId === account.id || undefined}
      onClick={() => onOpen(account.id)}
    />
  );
}

/** 信用卡的次行：哪天結帳、還有幾天、這一期刷了多少。伺服器沒有繳款截止日，所以不寫。 */
function CardDetail({ account, today, canWrite, excluded }: { account: Account; today: string; canWrite: boolean; excluded: string }) {
  const { t } = useWords();
  const closing = closingOf(account, today);
  if (!closing) return <>{[t(canWrite ? 'ui.accounts.closing.unset' : 'ui.accounts.closing.unsetViewer'), excluded].filter(Boolean).join(' · ')}</>;
  return (
    <>
      <span className="block">{t(closing.days === 0 ? 'ui.accounts.closing.today' : 'ui.accounts.closing.days', { date: shortDate(closing.date), count: closing.days })}</span>
      <span className="block">{t('ui.accounts.closing.spent')} <Money value={account.cycleSpending} currency={account.currency} />{excluded && ` · ${excluded}`}</span>
    </>
  );
}
