/** 對帳欄位依 UTF-16 單位限制長度，避免在代理對中間切斷字元。 */
export function limitField(value: string, max: number): string {
  if (value.length <= max) return value;
  const left = value.charCodeAt(max - 1);
  const right = value.charCodeAt(max);
  const splitsPair = left >= 0xd800 && left <= 0xdbff && right >= 0xdc00 && right <= 0xdfff;
  return value.slice(0, splitsPair ? max - 1 : max);
}
