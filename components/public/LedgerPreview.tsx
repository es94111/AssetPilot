import { BookOpen, ChartNoAxesColumnIncreasing, Wallet } from 'lucide-react';
import { KawaiiPilotMascot } from '@/components/icons/KawaiiIcons';
import { getTranslator } from '@/lib/i18n/getDictionary';
import styles from './LedgerPreview.module.css';

// All three pages are illustrative, static examples. Switching tabs never touches a ledger.
const pages = [
  {
    id: 'cash', tab: 'public.home.preview.cash', icon: BookOpen,
    title: 'dashboard.overview.balance', difference: [52000, 33400],
    rows: ['dashboard.overview.income', 'dashboard.overview.expense'],
    colors: ['var(--income)', 'var(--expense)'],
  },
  {
    id: 'budget', tab: 'mobileLegacy.budgets', icon: Wallet,
    title: 'public.home.preview.foodRemaining', difference: [8000, 4800],
    rows: ['public.home.preview.foodBudget', 'features.budget.spent'],
    colors: ['var(--net)', 'var(--expense)'],
  },
  {
    id: 'stocks', tab: 'mobileLegacy.holdings', icon: ChartNoAxesColumnIncreasing,
    title: 'notifications.labels.unrealizedPL', difference: [64000, 60000],
    rows: ['features.stocks.portfolio.marketValue', 'features.stocks.portfolio.totalCost'],
    colors: ['var(--income)', 'var(--net)'],
  },
] as const;

const formatNumber = new Intl.NumberFormat('zh-TW');

export default function LedgerPreview() {
  const t = getTranslator();
  return (
    <div className={styles.scene}>
      <div className={styles.book}>
        <fieldset className={styles.spread}>
          <legend className="sr-only">{t('public.home.preview.switchPage')}</legend>
          {pages.map(({ id, tab, icon: Icon }) => (
            <label key={id} className={styles.tab}>
              <input type="radio" name="ledger-preview" value={id} defaultChecked={id === 'cash'} aria-controls={`sample-${id}`} />
              <span><Icon size={16} aria-hidden="true" />{t(tab)}</span>
            </label>
          ))}
          <div className={styles.paper}>
            <div className={styles.imprint}>
              <span>{t('public.home.preview.sample')}</span>
              <KawaiiPilotMascot size={32} aria-hidden="true" />
            </div>
            {pages.map(({ id, title, difference, rows, colors }) => (
              <section key={id} id={`sample-${id}`} data-page={id} className={styles.page} aria-labelledby={`sample-title-${id}`}>
                <h2 id={`sample-title-${id}`}>{t(title)}</h2>
                <p className={styles.amount}><span>NT$</span> {formatNumber.format(difference[0] - difference[1])}</p>
                <dl className={styles.rows}>
                  {rows.map((row, index) => (
                    <div className={styles.row} key={row}>
                      <dt>{t(row)}</dt>
                      <dd>
                        NT$ {formatNumber.format(difference[index])}
                        <span className={styles.track} aria-hidden="true">
                          <i style={{ width: `${100 * difference[index] / difference[0]}%`, background: colors[index] }} />
                        </span>
                      </dd>
                    </div>
                  ))}
                </dl>
              </section>
            ))}
          </div>
        </fieldset>
        <div className={styles.rings} aria-hidden="true"><i /><i /><i /><i /></div>
      </div>
      <div className={styles.pencil} aria-hidden="true" />
    </div>
  );
}
