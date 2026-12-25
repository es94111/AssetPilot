/** `美元`。瀏覽器不認得時是 null。瀏覽器寫「新台幣」，全站都寫「台幣」。 */
export function currencyWord(code: string): string | null {
  if (code === 'TWD') return '台幣';
  try {
    const name = new Intl.DisplayNames(['zh-Hant-TW'], { type: 'currency' }).of(code);
    return name && name !== code ? name : null;
  } catch {
    return null;
  }
}

/** `美元 USD`，名稱在前，和 App 相同。不認得時只寫代碼。 */
export function currencyName(code: string): string {
  const word = currencyWord(code);
  return word ? `${word} ${code}` : code;
}
