'use client';

import { useCallback, type ReactNode } from 'react';
import { useSearchParams } from 'next/navigation';
import DashboardRecordLink from '@/components/features/transactions/DashboardRecordLink';
import { useT } from '@/components/i18n/I18nProvider';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { useApiData } from '@/hooks/useApiData';
import { apiGet } from '@/lib/clientApi';
import type { DashboardResponse } from '@/lib/dashboardHelpers';
import { DashboardBody } from './components/DashboardBody';
import { DashboardFilters } from './components/DashboardFilters';
import { DashboardPersonalization } from './components/DashboardPersonalization';

function DashboardFrame({ actions, period, children }: { actions?: ReactNode; period: ReactNode; children: ReactNode }) {
  const { t } = useT();
  return (
    <div className="dashboard-page mx-auto w-full max-w-[1600px] space-y-6 md:space-y-8">
      <header className="dashboard-page-header">
        <div className="page-header">
          <h1>{t('dashboard.title')}</h1>
        </div>
        <div className="flex min-h-11 flex-wrap justify-end gap-2">{actions}</div>
        <div className="dashboard-period">{period}</div>
      </header>
      {children}
    </div>
  );
}

const periodPlaceholder = <div className="ui-skeleton h-11 w-60 rounded-2xl" aria-hidden="true" />;

/** 高度比照預設區塊，資料到了以後版面不會大幅位移，返回上一頁也能還原捲動位置。 */
function BodySkeleton() {
  const { t } = useT();
  return (
    <div className="space-y-6 md:space-y-8" aria-busy="true">
      <span className="sr-only" role="status">{t('common.loading')}</span>
      <div className="ui-skeleton h-24 rounded-2xl md:h-11" aria-hidden="true" />
      <div className="ui-skeleton h-4 w-40" aria-hidden="true" />
      <div className="grid gap-4 xl:grid-cols-2" aria-hidden="true">
        <div className="ui-skeleton h-72 rounded-2xl md:h-44 xl:col-span-2" />
        <div className="ui-skeleton h-[28rem] rounded-2xl xl:col-span-2" />
        <div className="ui-skeleton h-72 rounded-2xl" />
        <div className="ui-skeleton h-72 rounded-2xl" />
      </div>
    </div>
  );
}

export function DashboardSkeleton() {
  return <DashboardFrame period={periodPlaceholder}><BodySkeleton /></DashboardFrame>;
}

export default function DashboardClient() {
  const { t, locale } = useT();
  const requested = useSearchParams().get('month') || '';
  const month = /^\d{4}-(0[1-9]|1[0-2])$/.test(requested) ? requested : '';
  const load = useCallback(
    (): Promise<DashboardResponse> => apiGet(month ? `/api/dashboard?yearMonth=${month}` : '/api/dashboard'),
    [month],
  );
  const { data, error, loading, reload } = useApiData(load);

  const selectedMonth = data?.yearMonth || month;
  return (
    <DashboardFrame
      actions={(
        <>
          {data && (
            <DashboardPersonalization
              initialLayout={data.preferences.layout}
              initialUpdatedAt={data.preferences.updatedAt}
              onSaved={reload}
            />
          )}
          <DashboardRecordLink />
        </>
      )}
      period={selectedMonth
        ? <DashboardFilters selectedMonth={selectedMonth} thisMonth={data?.cashOutlook.today.slice(0, 7)} />
        : loading ? periodPlaceholder : null}
    >
      {error
        ? <LoadErrorState error={error} onRetry={reload} />
        : data
          ? <div className="space-y-6 md:space-y-8" aria-busy={loading}><DashboardBody data={data} locale={locale} t={t} /></div>
          : <BodySkeleton />}
    </DashboardFrame>
  );
}
