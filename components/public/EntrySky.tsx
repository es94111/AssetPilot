'use client';

import { useSyncExternalStore, type ReactNode } from 'react';
import { useSky } from '@/components/charts/hooks';
import { Plane } from '@/components/charts/Plane';
import { entrySkyScript } from '@/lib/entrySky';
import { cn } from '@/lib/utils';

/** 每 6 分鐘換一次值就夠，天空一天只換四次。 */
const hourNow = () => { const now = new Date(); return now.getHours() + Math.floor(now.getMinutes() / 6) / 10; };
const watchClock = (changed: () => void) => { const timer = setInterval(changed, 60_000); return () => clearInterval(timer); };

/** 還沒登入的頁面最外層。天空跟著裝置的時間換清晨、白天、黃昏、夜晚，深色主題固定用夜晚。 */
export function EntryPage({ children, className }: { children: ReactNode; className?: string }) {
  const sky = useSky(useSyncExternalStore(watchClock, hourNow, () => 12));
  return (
    <div className={cn('entry', className)} data-sky={sky} suppressHydrationWarning>
      <script suppressHydrationWarning dangerouslySetInnerHTML={{ __html: entrySkyScript }} />
      {children}
    </div>
  );
}

/** 天空、雲、星星與山，鋪滿最近的 .entry-air。樣式在 app/brand-entrance.css。 */
export function EntrySky() {
  return (
    <div className="entry-sky" aria-hidden="true">
      <span className="entry-glow" /><span className="entry-stars" />
      <i className="entry-cloud" /><i className="entry-cloud" /><i className="entry-cloud" />
      <b className="entry-ridge" /><b className="entry-ridge" /><b className="entry-ridge" /><b className="entry-ridge" />
    </div>
  );
}

/** 從左邊的山起飛的航線。landed 是飛機停在那裡，前面沒有路，離線頁用。 */
export function EntryFlight({ landed = false }: { landed?: boolean }) {
  return (
    <div className="entry-flight" aria-hidden="true">
      <svg viewBox="0 0 1000 100" preserveAspectRatio="none">
        <path className="flown" d="M0 104C40 100 60 78 96 72S190 66 250 60 330 46 410 42 520 38 590 32 690 22 760 21" />
        {!landed && <path className="ahead" d="M790 19C840 16 870 6 910 2S970-4 1000-8" />}
      </svg>
      <svg className="plane" viewBox="0 0 48 48"><Plane /></svg>
    </div>
  );
}
