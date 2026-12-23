// 儀表板版面：Cookie、資料庫舊設定與輸入的整理。
import { int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const dashboard = await lib('dashboardPreferences');
const cookies = await lib('dashboardPreferenceCookies');
const id = () => rnd() < 0.85 ? pick(dashboard.DASHBOARD_MODULE_IDS) : pick(['unknown', '', 1, null, true, ['summary'], 'Summary']);
const list = () => rnd() < 0.85 ? series(int(0, 14), id) : pick([null, 'summary', {}, 1, true]);
const layout = () => {
  const out = {};
  if (rnd() < 0.3) out.version = pick([1, 2, 3, 99, 'x']);
  if (rnd() < 0.8) out.moduleOrder = list();
  if (rnd() < 0.8) out.hiddenModules = list();
  return out;
};
// 不含物件與陣列形式的版本，它們只會出現在手動改過的 Cookie。
const stamp = () => pick([0, 1, int(0, 9999), 1766448000000, 1.5, -1, '5', '', ' 7 ', 'abc', null, true]);
const broken = ['', '  ', '%', '{broken', 'null', '[]', '1', '"text"', '{}', '%7B%7D', '%E4', 'undefined'];
const cookie = () => {
  const pickShape = rnd();
  if (pickShape < 0.15) return pick(broken);
  if (pickShape < 0.3) return encodeURIComponent(JSON.stringify(layout()));
  const state = { layout: pick([layout, layout, layout, layout, () => JSON.stringify(layout()), () => pick([null, [], 1, 'x', ''])])() };
  if (rnd() < 0.9) state.updatedAt = stamp();
  const text = JSON.stringify(state);
  return rnd() < 0.8 ? encodeURIComponent(text) : text;
};
const saved = () => rnd() < 0.2 ? pick(broken) : JSON.stringify(rnd() < 0.1 ? JSON.stringify(layout()) : layout());
save('dashboard-layout', series(4000, (i) => {
  const [value, raw, legacy, user] = [rnd() < 0.1 ? pick([null, [], 'x', 1]) : layout(), cookie(), saved(), pick(['', ' ', ' u ', 'u', '使用者', 'user-' + i])];
  const updatedAt = pick([0, 1, 1766448000000, int(0, 99999)]);
  return {
    value, normalized: dashboard.normalizeDashboardLayout(value),
    cookie: raw, state: dashboard.parseDashboardLayoutCookieStateOrNull(raw),
    legacy, resolved: dashboard.resolveDashboardLayoutPreference(null, legacy),
    updatedAt, serialized: dashboard.serializeDashboardLayoutCookie(value, updatedAt),
    user, name: cookies.dashboardLayoutCookieName(user),
  };
}));
