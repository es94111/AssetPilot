'use client';

import { Line } from '@/components/charts';
import { useHomeData } from '../../home/useHomeData';
import { isCard, round2, type Account } from '../model';
import { useWords } from '../words';

/** GET /api/accounts/{id}/history：每個月底一點，最後一點是今天，由舊到新。 */
interface History { currency: string; points: { date: string; balance: number; /** 沒有匯率時是 null。 */ balanceTwd: number | null }[] }

/** 近一年的餘額。信用卡畫的是欠款，往上代表欠得更多。 */
export function BalanceTrend({ account }: { account: Account }) {
  const { t, hidden, say } = useWords();
  const history = useHomeData<History>(`/api/accounts/${encodeURIComponent(account.id)}/history?months=12`);
  const card = isCard(account);
  const all = history.data?.points ?? [];
  // 開始記帳以前都是 0，不畫。
  const first = all.findIndex(({ balance }) => balance !== 0);
  const points = first < 0 ? [] : all.slice(first);
  const values = points.map(({ balance }) => (card ? -balance : balance));
  const diff = values.length > 1 ? round2(values.at(-1)! - values.at(-2)!) : null;
  if (history.data && points.length < 2) return <p className="type-body text-text2">{t(points.length ? 'ui.accounts.trend.short' : 'ui.accounts.trend.empty')}</p>;
  const words = card ? 'Card' : '';
  return (
    <div data-account-trend={history.data ? 'ready' : 'waiting'}>
      <Line
        key={account.id} height={168} hidden={hidden} currency={account.currency}
        dates={points.map(({ date }) => date)} series={[{ id: 'balance', name: t(card ? 'ui.accounts.owed' : 'ui.accounts.balance'), values }]}
        conclusion={diff === null ? undefined : diff === 0 ? t('ui.accounts.trend.same') : t(`ui.accounts.trend.${diff > 0 ? 'more' : 'less'}${words}`, { amount: say(Math.abs(diff), account.currency) })}
        state={history.data ? 'ready' : history.error ? 'error' : 'loading'} updating={history.loading && !!history.data} onRetry={history.reload}
      />
    </div>
  );
}
