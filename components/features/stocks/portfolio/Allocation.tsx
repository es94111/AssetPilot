'use client';

import { useMemo, useState } from 'react';
import { Segments } from '@/components/charts';
import { useT } from '@/components/i18n/I18nProvider';
import { Card, CardHeader } from '@/components/ui/Card';
import { Segmented } from '@/components/ui/Segmented';
import { CATEGORY_COLORS } from '@/lib/generated/design';
import { useHideAmounts } from '@/lib/displayPreferences';
import { isCounted, type Holding } from '../shared/model';

type Group = 'stock' | 'market' | 'type';

/** 分布：個股、市場、類型各占多少。只算有股價和匯率的。 */
export function Allocation({ stocks, onOpen }: { stocks: readonly Holding[]; onOpen: (id: string) => void }) {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  const [group, setGroup] = useState<Group>('stock');
  const counted = useMemo(() => stocks.filter(isCounted), [stocks]);
  const items = useMemo(() => {
    const paint = <T extends { amount: number }>(parts: T[]) => parts.sort((a, b) => b.amount - a.amount).map((part, i) => ({ ...part, color: CATEGORY_COLORS[i % CATEGORY_COLORS.length] }));
    if (group === 'stock') return paint(counted.map((stock) => ({ id: stock.id, name: stock.name || stock.symbol, amount: stock.marketValueTwd })));
    const totals = new Map<string, number>();
    for (const stock of counted) {
      const key = group === 'market' ? stock.market : stock.stockType;
      totals.set(key, (totals.get(key) ?? 0) + stock.marketValueTwd);
    }
    return paint([...totals].map(([id, amount]) => ({ id, amount, name: t(group === 'market' ? (id === 'US' ? 'features.stocks.common.marketUs' : 'features.stocks.common.marketTaiwan') : `features.stocks.common.stockType.${id}`) })));
  }, [counted, group, t]);
  if (!counted.length) return null;
  const options = (['stock', 'market', 'type'] as const).map((value) => ({ value, label: t(`ui.invest.split.${value}`) }));
  return (
    <Card aria-labelledby="split-title" data-testid="allocation">
      <CardHeader id="split-title" title={t('ui.invest.split.title')} />
      <Segmented label={t('ui.invest.split.by')} value={group} onChange={setGroup} options={options} className="mb-3 w-full" />
      <Segments items={items} name={t('ui.invest.split.name', { by: t(`ui.invest.split.${group}`) })} hidden={hidden} others={group === 'stock' ? (count) => t('ui.invest.split.others', { count }) : undefined} onPick={group === 'stock' ? (segment) => { if (!segment.merged.length) onOpen(segment.id); } : undefined} />
    </Card>
  );
}
