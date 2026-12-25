'use client';

import { Download } from 'lucide-react';
import { useEffect, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { useInstall } from './install';

const DISMISS_KEY = 'assetpilot.installPromptDismissed';
const FIRST_KEY = 'assetpilot.firstSeen';
const WAIT_MS = 20 * 60 * 60 * 1000;

/** 第一天先讓人熟悉，隔天才提一次。按過「不用了」就不再提，之後可以從「更多」安裝。 */
function mayAsk(): boolean {
  try {
    if (localStorage.getItem(DISMISS_KEY) === '1') return false;
    const first = Number(localStorage.getItem(FIRST_KEY));
    if (!first) localStorage.setItem(FIRST_KEY, String(Date.now()));
    return first > 0 && Date.now() - first > WAIT_MS;
  } catch {
    return false; // 瀏覽器不給用儲存空間，記不住答案，就不問
  }
}

/** 註冊 Service Worker，並提醒可以裝到這台裝置。 */
export default function PwaRegistrar() {
  const { t } = useT();
  const install = useInstall();
  const [asking, setAsking] = useState(false);

  useEffect(() => {
    setAsking(mayAsk());
    // 開發時的檔名沒有雜湊，快取會讀到舊程式，所以只在正式版註冊。
    if (process.env.NODE_ENV !== 'production' || !('serviceWorker' in navigator)) return;
    navigator.serviceWorker.register('/sw.js').catch((error) => console.warn('[pwa] service worker registration failed', error));
  }, []);

  if (!install || !asking) return null;
  const done = () => {
    try { localStorage.setItem(DISMISS_KEY, '1'); } catch { /* 記不住時，這次先收起來 */ }
    setAsking(false);
  };
  return (
    <div role="status">
      <div className="shell-float">
        <Download size={20} strokeWidth={1.75} aria-hidden="true" />
        <p>{t('ui.shell.install.hint')}</p>
        <div className="shell-float-actions">
          <Button type="button" variant="ghost" onClick={done}>{t('ui.shell.install.no')}</Button>
          <Button type="button" onClick={() => { done(); void install(); }}>{t('ui.shell.install.do')}</Button>
        </div>
      </div>
    </div>
  );
}
