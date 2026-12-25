'use client';

import { useEffect, useRef } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { ErrorState } from '@/components/ui/AsyncState';
import { Card } from '@/components/ui/Card';
import { SkeletonRows } from '@/components/ui/Skeleton';
import type { Holding } from '../shared/model';
import styles from '../shared/tabs.module.css';
import { useSource } from '../shared/useRows';
import { FeeCard } from './FeeCard';
import { asFees } from './fees';
import { GainCard } from './GainCard';
import { StatusCard } from './StatusCard';

export const SETTINGS_HREF = '/stocks/portfolio#stock-settings';

/** 股票設定：漲跌顏色、手續費與稅率、股價與下市。放在持股頁的最下面，和 App 相同。 */
export function StockSettings({ stocks, today, canWrite }: { stocks: readonly Holding[]; today: string; canWrite: boolean }) {
  const { t } = useT();
  const fees = useSource('/api/stock-settings', asFees);
  const title = useRef<HTMLHeadingElement>(null);
  // 從別頁連過來時內容是後來才畫的，瀏覽器找不到位置。
  useEffect(() => {
    if (window.location.hash !== '#stock-settings') return;
    title.current?.scrollIntoView({ block: 'start' });
    title.current?.focus({ preventScroll: true });
  }, []);
  return (
    <section aria-labelledby="stock-settings" className={styles.settings} data-testid="stock-settings">
      <h2 id="stock-settings" ref={title} tabIndex={-1} className="type-section scroll-mt-32 px-1 outline-none">{t('ui.invest.set.title')}</h2>
      <div className={styles.settingsCards}>
        <div className={styles.sections}>
          <GainCard />
          {fees.value ? <FeeCard settings={fees.value} canWrite={canWrite} /> : fees.error ? <ErrorState error={fees.error} title={t('ui.invest.set.feesFailed')} onRetry={fees.reload} /> : <Card padded={false}><SkeletonRows count={4} /></Card>}
        </div>
        <StatusCard stocks={stocks} today={today} canWrite={canWrite} />
      </div>
    </section>
  );
}
