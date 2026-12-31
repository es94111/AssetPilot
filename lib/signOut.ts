// lib/signOut.ts — 登出這台裝置（client-side only）
import { pauseLoginRedirect } from './clientApi';
import { notifyOfflineQueueLogout } from './clientOfflineQueue';

/**
 * 登出後到登入頁。伺服器確定登出以後才清掉這台裝置上的身分，失敗時丟出錯誤，畫面留在原地。
 *
 * returnTo 只在「換一個帳號繼續同一件事」時給，例如邀請是寄給自己的另一個信箱。
 * 平常登出不給，否則下一位登入的人會被帶到上一位的頁面。
 */
export async function signOut(returnTo = ''): Promise<void> {
  pauseLoginRedirect(true);
  try {
    const response = await fetch('/api/auth/logout', { method: 'POST' });
    if (!response.ok) throw new Error();
  } catch (error) {
    pauseLoginRedirect(false);
    throw error;
  }
  notifyOfflineQueueLogout();
  window.location.assign(returnTo ? `/login?returnTo=${encodeURIComponent(returnTo)}` : '/login');
}
