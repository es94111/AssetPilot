// 由 tools/generate-design-tokens.mjs 從 shared/design/tokens.json 產生，不要手改。
export type SkyName = 'dawn' | 'day' | 'dusk' | 'night';

/** 每種天空從幾點開始。hour 是帳本時區的時間，可以有小數。 */
export function skyAt(hour: number): SkyName {
  if (hour >= 18.5) return 'night';
  if (hour >= 16.5) return 'dusk';
  if (hour >= 8) return 'day';
  if (hour >= 5) return 'dawn';
  return 'night';
}

/** 動畫的毫秒數與曲線。不要從 CSS 變數讀：正式版的 CSS 會把 150ms 縮成 .15s。 */
export const MOTION = { press: 100, toggle: 150, expand: 200, dialog: 220, sheet: 280, exit: 150, chart: 300, mark: 1600, ease: 'cubic-bezier(0.22, 1, 0.36, 1)' } as const;

export const CATEGORY_COLORS = ['var(--cat1)', 'var(--cat2)', 'var(--cat3)', 'var(--cat4)', 'var(--cat5)', 'var(--cat6)', 'var(--cat7)', 'var(--cat8)', 'var(--cat9)', 'var(--cat10)'] as const;
