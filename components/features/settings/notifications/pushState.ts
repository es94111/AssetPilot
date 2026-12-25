import { readAgent } from '../shared/device.ts';

export interface PushDevice {
  id: string; endpointHost: string; userAgent: string; createdAt: number; lastSuccessAt: number | null; disabled: boolean; isCurrent: boolean;
}
export type PushState = 'loading' | 'unread' | 'closed' | 'install' | 'unsupported' | 'blocked' | 'on' | 'stopped' | 'off';

export interface PushFacts {
  /** 伺服器有沒有開放推播。null 代表還沒讀到。 */
  open: boolean | null;
  /** 有沒有讀取失敗，而且沒有之前的內容。 */
  failed: boolean;
  supported: boolean;
  /** iPhone、iPad 的瀏覽器裡，還沒有從主畫面打開。 */
  needsInstall: boolean;
  permission: string;
  devices: readonly PushDevice[] | null;
}

/** 這台裝置現在收不收得到通知。瀏覽器自己留著的訂閱不算，要伺服器說是這個帳號的才算。 */
export function pushState({ open, failed, supported, needsInstall, permission, devices }: PushFacts): PushState {
  if (failed) return 'unread';
  if (open === null || !devices) return 'loading';
  if (!open) return 'closed';
  if (!supported) return needsInstall ? 'install' : 'unsupported';
  if (permission === 'denied') return 'blocked';
  const here = devices.find((device) => device.isCurrent);
  return !here || permission !== 'granted' ? 'off' : here.disabled ? 'stopped' : 'on';
}

/** 瀏覽器擋住通知時，要看哪一種步驟。 */
export function blockedSteps(agent: string, touchPoints: number): 'chrome' | 'android' | 'safari' | 'firefox' | 'ios' | 'other' {
  const { system, browser } = readAgent(agent, touchPoints);
  if (system === 'iPhone' || system === 'iPad') return 'ios';
  if (browser === 'Firefox') return 'firefox';
  if (browser === 'Safari') return 'safari';
  if (!browser) return 'other';
  return system === 'Android' ? 'android' : 'chrome';
}
