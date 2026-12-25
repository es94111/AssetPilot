'use client';

import { useSearchParams } from 'next/navigation';
import { useCallback } from 'react';
import { isCalendarIsoDate, type CalendarView } from '@/lib/calendarDates';
import { changeUrl } from '../transactions/list/urlState';

/** 選了哪一天（day）與月或週（view）寫在網址上。不用 date，那是「記一筆」的日期。今天與月檢視是預設，不寫。 */
export function useCalendarUrl(today: string) {
  const params = useSearchParams();
  const wanted = params.get('day');
  const day = isCalendarIsoDate(wanted) && wanted > '1900' ? wanted : today;
  const view: CalendarView = params.get('view') === 'week' ? 'week' : 'month';
  const go = useCallback((patch: { day?: string; view?: CalendarView }) => changeUrl((query) => {
    if (patch.day === today) query.delete('day');
    else if (patch.day) query.set('day', patch.day);
    if (patch.view === 'week') query.set('view', 'week');
    else if (patch.view) query.delete('view');
  }, {}), [today]);
  return { day, view, go };
}
