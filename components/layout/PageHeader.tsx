'use client';

import { ChevronLeft, ChevronRight } from 'lucide-react';
import { usePathname } from 'next/navigation';
import { useLayoutEffect, useRef, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import type { SkyName } from '@/lib/generated/design';
import { sectionOf } from './navigation';
import SectionTabs from './SectionTabs';
import { useShell } from './ShellContext';
import ShellNotices from './ShellNotices';

export type PageMonth = {
  /** `2026-12`。還不知道是哪個月時給空字串，會先留下同樣高度的位置。 */
  value: string;
  onChange: (value: string) => void;
  /** 帳本時區的這個月。給了以後，看其他月份時會出現「回到本月」。 */
  current?: string;
  /** 最晚可以看到哪個月，預設不限制。 */
  max?: string;
  /** 手機上不在這裡顯示，頁面自己把 <MonthSwitch compact> 放在內容的第一行。首頁用，才不會多占一列。 */
  elsewhereOnPhone?: boolean;
};

export type PageHeaderProps = {
  /** 這一頁的 <h1>，整頁只會有這一個。 */
  title: string;
  month?: PageMonth;
  /** 這一頁自己的按鈕。「記一筆」由外框負責，不要放進來。 */
  actions?: ReactNode;
  /** 預設依網址顯示這一區的分頁。false 不顯示，也可以換成自己的。 */
  tabs?: ReactNode | false;
  /** 頂欄變透明，文字改用天空的顏色。深色主題一律用夜晚。往下捲後會換回有底色的樣子。 */
  sky?: SkyName;
  /** 放在頂欄和內容後面的背景，從畫面最上面開始畫，例如首頁的天空。 */
  backdrop?: ReactNode;
  /** 內容最寬多少：一般 1200，交易表和年度月表用 wide（1560）。 */
  width?: 'default' | 'wide';
  /** 手機上不顯示標題，報讀軟體仍然讀得到。首頁用，因為主數字就是標題。 */
  hideTitleOnPhone?: boolean;
};

/**
 * 頁面用它宣告標題、月份、按鈕與分頁，外框決定放哪裡：
 * 電腦和平板在頂欄裡，手機在內容最上面。用法與注意事項見同資料夾的 README.md。
 */
export default function PageHeader({ title, month, actions, tabs, sky, backdrop, width = 'default', hideTitleOnPhone }: PageHeaderProps) {
  const { setSky } = useShell();
  useLayoutEffect(() => {
    setSky(sky ?? null);
    return () => setSky(null);
  }, [setSky, sky]);
  const row = useStacked();

  return (
    <div className="page-head" data-page-head data-width={width} data-actions={actions ? '' : undefined}>
      {backdrop && <div className="page-backdrop">{backdrop}</div>}
      <div ref={row} className="page-head-row" data-bare={hideTitleOnPhone && (!month || month.elsewhereOnPhone) && !actions ? '' : undefined}>
        <h1 data-quiet className={hideTitleOnPhone ? 'page-head-title is-phone-hidden' : 'page-head-title'}>{title}</h1>
        {month && <MonthSwitch {...month} />}
        {actions && <div className="page-head-actions">{actions}</div>}
      </div>
      {tabs === undefined ? <SectionTabs /> : tabs}
      <ShellNotices />
    </div>
  );
}

/**
 * 頁名、月份與按鈕和右邊的工具放不放得進同一行。用量的，不用斷點：
 * 標題長度、按鈕數量、字級放大都會影響。只有平板以上的樣式會用到 data-stacked。
 */
function useStacked() {
  const row = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const node = row.current;
    const main = node?.closest<HTMLElement>('.shell-main');
    const tools = document.querySelector<HTMLElement>('.shell-tools');
    if (!node || !main || !tools) return;
    const measure = () => {
      // 先還原成同一行再量，否則會拿換行後的寬度來判斷，來回跳動。
      node.removeAttribute('data-stacked');
      const items = [...node.children] as HTMLElement[];
      const gap = parseFloat(getComputedStyle(node).columnGap) || 0;
      const needed = items.reduce((sum, item) => sum + Math.max(item.offsetWidth, item.scrollWidth), gap * (items.length - 1));
      const style = getComputedStyle(main);
      const free = main.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight) - tools.offsetWidth - 8;
      node.toggleAttribute('data-stacked', items.length > 1 && needed > free);
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(main);
    observer.observe(tools);
    // 換月份會多出「回到本月」，按鈕也可能晚一點才出現。
    const changes = new MutationObserver(measure);
    changes.observe(node, { childList: true, subtree: true, characterData: true });
    return () => {
      observer.disconnect();
      changes.disconnect();
    };
  }, []);
  return row;
}

/**
 * 還沒改用 PageHeader 的頁面由外框補上：頂欄寫這一區的名稱，下面是分頁。
 * 頁面一旦宣告了 PageHeader，樣式表就會把這一份整個藏起來，不會閃，標題也不會重複。
 */
export function FallbackHeader({ heading }: { heading: string | null }) {
  const pathname = usePathname();
  const { t } = useT();
  const section = sectionOf(pathname);
  return (
    <div className="page-head page-head-fallback">
      {heading && <h1 className="sr-only">{heading}</h1>}
      <div className="page-head-row" data-bare="">
        <span className="page-head-title is-phone-hidden" aria-hidden="true">{section ? t(section.label) : ''}</span>
      </div>
      <SectionTabs />
      <ShellNotices />
    </div>
  );
}

function shiftMonth(value: string, delta: number) {
  const [year, month] = value.split('-').map(Number);
  const index = year * 12 + month - 1 + delta;
  return `${Math.floor(index / 12)}-${String((index % 12) + 1).padStart(2, '0')}`;
}

/** compact 只看得到箭頭，月份仍然會報讀。放在已經寫著幾月的標題旁邊，平板以上不顯示。 */
export function MonthSwitch({ value, onChange, current, max, elsewhereOnPhone, compact }: PageMonth & { compact?: boolean }) {
  const { t } = useT();
  const place = compact ? 'phone' : elsewhereOnPhone ? 'bar' : undefined;
  if (!value) return <div className="month-switch" data-place={place} aria-hidden="true" />;
  const [year, month] = value.split('-').map(Number);
  const back = current && current !== value && (
    <button type="button" className="month-switch-current" onClick={() => onChange(current)}>{t('ui.shell.month.current')}</button>
  );
  return (
    <div className="month-switch" data-place={place} data-quiet role="group" aria-label={t('ui.shell.month.label', { year, month })}>
      {/* 靠右放時，箭頭才不會因為多了這個按鈕而移動。 */}
      {compact && back}
      <button type="button" onClick={() => onChange(shiftMonth(value, -1))} aria-label={t('ui.shell.month.previous')} title={t('ui.shell.month.previous')}>
        <ChevronLeft size={18} strokeWidth={1.75} aria-hidden="true" />
      </button>
      <span className={compact ? 'sr-only' : 'month-switch-label'} aria-live="polite">{t('ui.shell.month.label', { year, month })}</span>
      <button type="button" disabled={!!max && value >= max} onClick={() => onChange(shiftMonth(value, 1))} aria-label={t('ui.shell.month.next')} title={t('ui.shell.month.next')}>
        <ChevronRight size={18} strokeWidth={1.75} aria-hidden="true" />
      </button>
      {!compact && back}
    </div>
  );
}
