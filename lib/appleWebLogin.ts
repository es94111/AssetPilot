/** 將授權起點限制在 Apple，以免登入回應被當成通用跳轉。 */
export function appleAuthorizeURL(value: unknown): string {
  if (typeof value !== 'string') throw new Error('Missing Apple authorization URL');
  const url = new URL(value);
  if (url.origin !== 'https://appleid.apple.com' || url.pathname !== '/auth/authorize' || url.username || url.password) {
    throw new Error('Invalid Apple authorization URL');
  }
  return url.href;
}
