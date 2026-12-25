/** 台灣使用者最常選的排前面。 */
export const COMMON_ZONES = ['Asia/Taipei', 'Asia/Tokyo', 'Asia/Hong_Kong', 'Asia/Shanghai', 'Asia/Singapore', 'Asia/Seoul', 'Europe/London', 'America/Los_Angeles', 'America/New_York', 'Australia/Sydney'];

/** 時區的中文名稱，例如「台北標準時間」。瀏覽器不認得時用原本的代號。 */
export function zoneName(zone: string, locale: string): string {
  try {
    const name = new Intl.DateTimeFormat(locale, { timeZone: zone, timeZoneName: 'longGeneric' }).formatToParts(0).find((part) => part.type === 'timeZoneName')?.value;
    return name && !/^GMT/.test(name) ? name : zone;
  } catch { return zone; }
}

export const deviceZone = () => { try { return Intl.DateTimeFormat().resolvedOptions().timeZone || ''; } catch { return ''; } };

/** 全部可以選的時區，現在的那一個一定在裡面。 */
export function allZones(current: string): string[] {
  const list = typeof Intl.supportedValuesOf === 'function' ? Intl.supportedValuesOf('timeZone') : [];
  return [...new Set([current, ...COMMON_ZONES, ...list])].filter(Boolean);
}
