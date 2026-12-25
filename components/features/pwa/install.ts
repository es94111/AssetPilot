'use client';

import { useSyncExternalStore } from 'react';

/** Chrome、Edge 說可以安裝時給的事件，規格裡還沒有型別。 */
interface InstallEvent extends Event { prompt: () => Promise<unknown> }

/** 整個網頁共用一份，換頁也還在。提示卡和「更多」都用它。 */
let offer: InstallEvent | null = null;
const listeners = new Set<() => void>();
function keep(next: InstallEvent | null) {
  offer = next;
  for (const listener of listeners) listener();
}
if (typeof window !== 'undefined') {
  window.addEventListener('beforeinstallprompt', (event) => {
    event.preventDefault(); // 不要瀏覽器自己跳出來
    keep(event as InstallEvent);
  });
  window.addEventListener('appinstalled', () => keep(null));
}

const subscribe = (listener: () => void) => {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
};

async function install() {
  const event = offer;
  keep(null); // 同一個事件只能用一次
  await event?.prompt().catch(() => undefined);
}

/** 可以裝到這台裝置時回傳安裝的動作。已經裝好或瀏覽器不支援（例如 Safari）時是 null。 */
export function useInstall(): (() => Promise<void>) | null {
  return useSyncExternalStore(subscribe, () => offer, () => null) ? install : null;
}
