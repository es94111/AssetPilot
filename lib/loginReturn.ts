export function safeOAuthReturnTo(value: unknown): string {
  if (typeof value !== 'string' || value.length > 8192 || !value.startsWith('/') || value.startsWith('//') || /[\x00-\x1f\x7f]/.test(value)) return '';
  try {
    const parsed = new URL(value, 'https://assetpilot.invalid');
    if (
      parsed.origin !== 'https://assetpilot.invalid' ||
      // 與伺服器一致，路徑本身就要符合清單，不接受瀏覽器整理斜線或上層目錄後才符合的寫法。
      parsed.pathname !== value.split(/[?#]/, 1)[0] ||
      !['/oauth/authorize', '/settings/account', '/settings/admin', '/settings/export', '/settings/ledgers'].includes(parsed.pathname)
    ) return '';
    return `${parsed.pathname}${parsed.search}`;
  } catch {
    return '';
  }
}
