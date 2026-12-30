'use client';

import { ArrowRight, BriefcaseBusiness, CalendarDays, ChartNoAxesCombined, Check, FileSpreadsheet, House, Landmark, ListChecks, Wallet } from 'lucide-react';
import { Plane } from '@/components/charts/Plane';
import { useT } from '@/components/i18n/I18nProvider';
import { useIsDark } from '@/components/layout/ShellContext';
import { EntrySky } from '@/components/public/EntrySky';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { Money } from '@/components/ui/Money';
import styles from './guide.module.css';

const routes = {
  transfer: [Landmark, 'ui.guide.bank', Wallet, 'ui.guide.cash'],
  recurring: [CalendarDays, 'ui.guide.month', House, 'ui.guide.rent'],
  invest: [ChartNoAxesCombined, 'ui.guide.buy', BriefcaseBusiness, 'ui.guide.shares'],
  import: [FileSpreadsheet, 'CSV', ListChecks, 'ui.guide.match'],
} as const;

export type Scene = 'lunch' | 'budget' | 'report' | keyof typeof routes;

function Example({ lesson, practiced }: { lesson: Scene; practiced: boolean }) {
  const { t } = useT();
  const food = t('ui.guide.food'), lunch = t('ui.guide.lunch'), cash = t('ui.guide.cash');
  const row = <div className={styles.row}>
    <CategoryIcon name={lunch} parent={food} />
    <span>{lunch}<small className="type-sub block text-text2">{cash}</small></span>
    <Money kind="expense" value={120} className="type-amount-mid" />
  </div>;

  if (lesson === 'lunch') return practiced ? <>
    {row}
    <span className={styles.check}><Check size={18} />{food} · {lunch}</span>
  </> : <>
    <Money value={120} symbol className="type-amount-large" />
    <div className={styles.fields}>
      <span><Wallet size={17} />{cash}</span>
      <span><CategoryIcon name={lunch} parent={food} size="sm" />{food}</span>
    </div>
  </>;
  if (lesson === 'budget') return <>
    <div className={styles.line}>{t('ui.guide.budget')}<Money value={3000} symbol /></div>
    <div className={styles.meter}><i /></div>
    <div className={styles.line}>
      <span className="type-sub text-text2">{t('ui.guide.used')} <Money value={120} /></span>
      <span>{t('ui.guide.left')} <Money value={2880} /></span>
    </div>
  </>;
  if (lesson === 'report') return <>
    <div className={styles.line}>{t('ui.guide.report')}<span className={styles.check}>{food}</span></div>
    {row}
  </>;

  const [From, from, To, to] = routes[lesson];
  return <>
    <div className={styles.route}>
      <span><From />{from === 'CSV' ? from : t(from)}</span>
      <ArrowRight className={styles.arrow} />
      <span><To />{t(to)}</span>
    </div>
    <strong className={styles.outcome}>
      {lesson === 'invest' ? t('ui.guide.stock') + ' · ' + t('ui.guide.units') :
        lesson === 'import' ? t('ui.guide.preview') : <Money symbol value={lesson === 'transfer' ? 500 : 12000} />}
    </strong>
  </>;
}

/** 固定範例和實際記帳表單分離。重播只換插圖，不會移動鍵盤焦點。 */
export function GuideScene({ lesson, replay }: { lesson: Scene; replay: number }) {
  const dark = useIsDark();
  const start = lesson === 'lunch' && !replay;
  return (
    <div aria-hidden="true" className={styles.sky} data-sky={dark ? 'night' : 'day'}>
      <EntrySky />
      <div key={lesson + replay} className={styles.stage} data-start={start || undefined}>
        <svg className={styles.flight} viewBox="0 0 340 58" fill="none">
          <path d="M0 39C105 39 178 18 340 18" stroke="var(--route)" strokeWidth="2" strokeDasharray=".5 7" strokeLinecap="round" />
          <path className={styles.trail} pathLength="1" d="M0 39C105 39 178 18 340 18" stroke="var(--route)" strokeWidth="2" />
          <g className={styles.plane}><g transform="scale(.64) translate(-24 -24)"><Plane /></g></g>
        </svg>
        <div className={styles.receipt}><Example lesson={lesson} practiced={!start} /></div>
      </div>
    </div>
  );
}
