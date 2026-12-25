'use client';

import { CircleDollarSign, Repeat } from 'lucide-react';
import { useEffect, useRef, type KeyboardEvent } from 'react';
import { useBox } from '@/components/charts/hooks';
import { useT } from '@/components/i18n/I18nProvider';
import { addCalendarDays, type CalendarView } from '@/lib/calendarDates';
import type { CalendarEvent } from '@/types/api';
import { weekKey } from '../home/format';
import { plannedExpense, type Day } from './model';
import { useDayWords, useEventWords } from './names';

const MOVES: Record<string, number> = { ArrowLeft: -1, ArrowRight: 1, ArrowUp: -7, ArrowDown: 7 };
/** 週檢視一天最多列幾項。 */
const MOST = 7;

/**
 * 月：六週的格子，每格寫那天花多少，深淺和首頁的每日消費相同。
 * 週：電腦七欄，每欄列出項目；窄的畫面改成一天一列。
 * 整個格子只占一個 Tab，用方向鍵換日子，走到邊緣會換到前後一段。
 */
export function Grid({ days, view, today, selected, inside, onSelect }: {
  days: Day[]; view: CalendarView; today: string; selected: string; inside: (date: string) => boolean; onSelect: (date: string) => void;
}) {
  const { t } = useT();
  const { ref, width, zoom } = useBox<HTMLDivElement>();
  const { fit, speak } = useDayWords(today);
  const byKeys = useRef(false);
  const grid = useRef<HTMLDivElement>(null);
  // 方向鍵換到別的月份時，格子整個換掉，焦點要跟著選到的那一天。
  useEffect(() => {
    if (!byKeys.current) return;
    byKeys.current = false;
    grid.current?.querySelector<HTMLElement>(`[data-day="${selected}"]`)?.focus();
  }, [selected]);
  function onKeyDown(event: KeyboardEvent) {
    if (event.altKey || event.ctrlKey || event.metaKey || !(event.key in MOVES)) return;
    const next = addCalendarDays(selected, view === 'week' && event.key.endsWith('Up') ? -1 : view === 'week' && event.key.endsWith('Down') ? 1 : MOVES[event.key]);
    if (!next) return;
    event.preventDefault();
    byKeys.current = true;
    onSelect(next);
  }
  const columns = view === 'month' || width >= 640 * zoom;
  const small = width / zoom < 560, size = (small ? 12 : 14) * zoom, room = small ? width / 7 - 4 : (width - 6 * 4) / 7 - 16;
  const amounts = (day: Day) => {
    const free = view === 'week' && !columns ? Infinity : room;
    const sum = (value: number, sign: '−' | '+', className?: string) => {
      const shown = value > 0 ? fit(value, sign, free, size) : null;
      return shown && <b className={className} style={shown.size < size ? { fontSize: shown.size } : undefined}>{shown.text}</b>;
    };
    return (
      <span aria-hidden="true" className="cal-sums">
        {sum(day.expense, '−')}{sum(day.income, '+', 'text-income')}{sum(plannedExpense(day), '−', 'cal-planned-sum')}
      </span>
    );
  };
  const marks = (day: Day) => (day.planned.length > 0 || day.dividends.length > 0) && (
    <span className="cal-marks">{day.planned.length > 0 && <Repeat strokeWidth={2} />}{day.dividends.length > 0 && <CircleDollarSign strokeWidth={2} />}</span>
  );
  return (
    <div ref={ref} className="cal-grid" data-view={view} data-columns={columns || undefined} data-small={small || undefined}>
      {columns && <div className="cal-weekdays" aria-hidden="true">{days.slice(0, 7).map(({ date }) => <span key={date}>{t(weekKey(date))}</span>)}</div>}
      <div ref={grid} className="cal-days" role="group" aria-label={t('ui.calendar.pickDay')} onKeyDown={onKeyDown}>
        {days.map((day) => (
          <button
            key={day.date} type="button" data-day={day.date} aria-pressed={day.date === selected} tabIndex={day.date === selected ? 0 : -1}
            className="cal-day" data-level={day.level || undefined} data-outside={!inside(day.date) || undefined} data-today={day.date === today || undefined} data-later={day.date > today || undefined} data-planned={day.planned.length > 0 || undefined}
            onClick={() => onSelect(day.date)}
          >
            <span className="sr-only">{speak(day)}</span>
            <span aria-hidden="true" className="cal-date"><span>{Number(day.date.slice(8))}</span>{view === 'week' && !columns && <small>{t(weekKey(day.date))}</small>}{view === 'month' && marks(day)}</span>
            {view === 'week' && <WeekItems day={day} columns={columns} />}
            {amounts(day)}
          </button>
        ))}
      </div>
    </div>
  );
}

function WeekItems({ day, columns }: { day: Day; columns: boolean }) {
  const { t } = useT();
  const { title } = useEventWords();
  const { events } = day;
  const name = (event: CalendarEvent) => (event.kind === 'recurring' ? `${title(event)}（${t('ui.calendar.plannedTag')}）` : title(event));
  if (!events.length) return <span aria-hidden="true" className="cal-items text-text3">{columns ? '' : t('ui.calendar.noEvents')}</span>;
  if (!columns) return <span aria-hidden="true" className="cal-items">{events.slice(0, 3).map(name).join('、')}{events.length > 3 && <span className="whitespace-nowrap">{t('ui.calendar.andMore', { count: events.length })}</span>}</span>;
  return (
    <span aria-hidden="true" className="cal-items">
      {events.slice(0, MOST).map((event) => <span key={event.id} data-planned={event.kind === 'recurring' || undefined}>{title(event)}</span>)}
      {events.length > MOST && <span className="text-text3">{t('ui.calendar.more', { count: events.length - MOST })}</span>}
    </span>
  );
}

/** 記號的說明，這段期間有才寫。 */
export function Legend({ days }: { days: Day[] }) {
  const { t } = useT();
  const planned = days.some((day) => day.planned.length > 0), dividends = days.some((day) => day.dividends.length > 0);
  if (!planned && !dividends) return null;
  return (
    <p className="cal-legend" aria-hidden="true">
      {planned && <span><Repeat strokeWidth={2} />{t('ui.calendar.legendPlanned')}</span>}
      {dividends && <span><CircleDollarSign strokeWidth={2} />{t('features.calendar.dividend')}</span>}
    </p>
  );
}
