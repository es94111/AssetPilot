/** 從瀏覽器的識別文字認出系統與瀏覽器。順序重要：Edge 和 Chrome 的內容也含有其他瀏覽器的名稱。 */
const SYSTEMS: readonly [RegExp, string][] = [
  [/iPhone/, 'iPhone'], [/iPad/, 'iPad'], [/Android/, 'Android'], [/Windows/, 'Windows'], [/CrOS/, 'Chromebook'], [/Mac OS X|Macintosh/, 'Mac'], [/Linux|X11/, 'Linux'],
];
const BROWSERS: readonly [RegExp, string][] = [
  [/Edg(e|A|iOS)?\//, 'Edge'], [/OPR\/|Opera/, 'Opera'], [/SamsungBrowser/, 'Samsung Internet'], [/Firefox\/|FxiOS/, 'Firefox'], [/Chrome\/|CriOS/, 'Chrome'], [/Safari\//, 'Safari'],
];
const first = (agent: string, list: readonly [RegExp, string][]) => list.find(([pattern]) => pattern.test(agent))?.[1] ?? '';

export function readAgent(agent: string, touchPoints = 0): { system: string; browser: string } {
  const system = first(agent, SYSTEMS);
  // iPad 的 Safari 預設說自己是 Mac，但 Mac 沒有觸控螢幕。
  return { system: system === 'Mac' && touchPoints > 1 ? 'iPad' : system, browser: first(agent, BROWSERS) };
}
