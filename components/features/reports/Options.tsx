'use client';

import { ChevronRight, Mail } from 'lucide-react';
import Link from 'next/link';
import { useMemo } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { SelectField } from '@/components/ui/Field';
import { Sheet } from '@/components/ui/Sheet';
import { reportBaseCurrencyOptions, REPORT_BASE_CURRENCY_DEFAULT, reportRateSourceLabelKey } from '@/lib/reportCurrency';
import { partsInTz } from '@/lib/userTime';
import type { ReportRateInfo } from '@/types/api';

/** 匯率從哪裡來、什麼時候的。用台幣時不必換算，不寫。 */
export function RateNote({ rate, timezone }: { rate?: ReportRateInfo; timezone: string }) {
  const { t } = useT();
  if (!rate || rate.baseCurrency === REPORT_BASE_CURRENCY_DEFAULT) return null;
  const key = reportRateSourceLabelKey(rate.source);
  const at = rate.fetchedAt ? Date.parse(rate.fetchedAt) : NaN;
  const { year, month, day, hour, minute } = partsInTz(timezone, Number.isNaN(at) ? null : at);
  const time = Number.isNaN(at) ? t('features.reports.rateTimestampUnavailable') : `${year}/${month}/${day} ${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`;
  return <p className="type-sub text-text2" data-testid="report-rate">{t('ui.reports.inCurrency', { currency: rate.baseCurrency })}{t('features.reports.rateSource', { source: key ? t(key) : rate.source, time })}</p>;
}

/** 不常改的：用哪一種幣別看、定期寄送。 */
export function Options({ open, onClose, currency, available, rate, timezone, onCurrency }: {
  open: boolean; onClose: () => void; currency: string; available?: string[]; rate?: ReportRateInfo; timezone: string; onCurrency: (currency: string) => void;
}) {
  const { t } = useT();
  const options = useMemo(() => reportBaseCurrencyOptions(available, currency), [available, currency]);
  return (
    <Sheet open={open} onOpenChange={(next) => { if (!next) onClose(); }} title={t('ux.reportOptions')}>
      <div className="grid gap-5">
        <div className="grid gap-2">
          <SelectField label={t('features.reports.baseCurrencyLabel')} hint={t('ui.reports.currencyHint')} options={options} value={currency} onChange={(event) => onCurrency(event.target.value)} />
          <RateNote rate={rate} timezone={timezone} />
        </div>
        <Link href="/settings/notifications#report-mail" className="rp-option">
          <Mail aria-hidden="true" strokeWidth={1.75} />
          <span><b>{t('ui.reports.schedule')}</b><small>{t('ui.reports.scheduleHint')}</small></span>
          <ChevronRight aria-hidden="true" />
        </Link>
      </div>
    </Sheet>
  );
}
