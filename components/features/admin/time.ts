'use client';

import { useMemo } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { useToday } from '@/components/features/plan/dates';
import { daysApart } from '@/lib/recurringSchedule';
import { partsInTz } from '@/lib/userTime';
import { dayIn, toMs, two } from './clock';

/** 後台的時間寫法，一律用帳本時區。 */
export function useAdminTime() {
  const { t } = useT();
  const timezone = useActiveLedger().timezone || 'Asia/Taipei';
  const today = useToday(timezone);
  return useMemo(() => {
    const date = (at: number) => {
      const { year, month, day } = partsInTz(timezone, at);
      return `${String(year) === today.slice(0, 4) ? '' : `${year}/`}${month}/${day}`;
    };
    return {
      timezone, today,
      /** 只有日期，今年的不寫年份。 */
      date: (value: number | string | null | undefined) => { const at = toMs(value); return at ? date(at) : '—'; },
      /** 今天 14:32、昨天 03:00、12/20 14:32。 */
      when: (value: number | string | null | undefined) => {
        const at = toMs(value);
        if (!at) return '—';
        const { hour, minute } = partsInTz(timezone, at);
        const ago = today ? daysApart(dayIn(timezone, at), today) : NaN;
        return `${ago === 0 ? t('ui.core.today') : ago === 1 ? t('ui.admin.time.yesterday') : date(at)} ${two(hour)}:${two(minute)}`;
      },
      /** 差多久：不到 1 秒、12 秒、3 分鐘、5 小時、2 天。 */
      span: (value: number) => {
        const seconds = Math.abs(value) / 1000;
        const [unit, count] = seconds < 1 ? ['none', 0] : seconds < 60 ? ['seconds', seconds] : seconds < 3600 ? ['minutes', seconds / 60] : seconds < 172_800 ? ['hours', seconds / 3600] : ['days', seconds / 86_400];
        return t(`ui.admin.time.${unit}`, { count: Math.round(count as number) });
      },
      /** 稽核明細要看到秒。 */
      exact: (value: number | string | null | undefined) => {
        const at = toMs(value);
        if (!at) return '—';
        const { year, month, day, hour, minute } = partsInTz(timezone, at);
        return `${year}/${two(month)}/${two(day)} ${two(hour)}:${two(minute)}:${two(Math.floor(at / 1000) % 60)}`;
      },
    };
  }, [t, timezone, today]);
}
