'use client';

import Script from 'next/script';
import { useCallback, useEffect, useRef, useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';

declare global {
  interface Window {
    turnstile?: {
      render: (container: string | HTMLElement, options: Record<string, unknown>) => string;
      reset: (widgetId?: string) => void;
      remove?: (widgetId: string) => void;
    };
  }
}

/**
 * Cloudflare 真人驗證，登入與救回帳號共用。沒有設定 siteKey 時什麼都不畫，ready 一直是 true。
 * token 只能用一次，送出後不論成功失敗都要 reset()。
 */
export function useTurnstile(siteKey: string | null, onPass?: () => void) {
  const { t, locale } = useT();
  const [loaded, setLoaded] = useState(false);
  const [blocked, setBlocked] = useState(false);
  const [token, setToken] = useState('');
  const box = useRef<HTMLDivElement>(null);
  const id = useRef<string | null>(null);
  const passed = useRef(onPass);
  useEffect(() => { passed.current = onPass; });

  useEffect(() => {
    if (!siteKey || !loaded || !window.turnstile || !box.current || id.current) return;
    const widget = window.turnstile.render(box.current, {
      sitekey: siteKey, action: 'login', theme: document.documentElement.classList.contains('dark-mode') ? 'dark' : 'light', appearance: 'always', language: locale,
      callback: (value: string) => { setToken(value || ''); if (value) passed.current?.(); },
      'expired-callback': () => setToken(''),
      'error-callback': () => setToken(''),
    });
    id.current = widget;
    return () => {
      window.turnstile?.remove?.(widget);
      if (id.current === widget) id.current = null;
      setToken('');
    };
  }, [siteKey, locale, loaded]);

  const reset = useCallback(() => {
    if (!id.current || !window.turnstile) return;
    window.turnstile.reset(id.current);
    setToken('');
  }, []);

  const reveal = () => box.current?.scrollIntoView({
    block: 'center', behavior: window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth',
  });

  const markLoaded = () => { setLoaded(true); setBlocked(false); };
  const widget: ReactNode = siteKey && (
    <>
      <Script
        src="https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit"
        strategy="afterInteractive" onLoad={markLoaded} onReady={markLoaded} onError={() => setBlocked(true)}
      />
      <div ref={box} role="group" className="flex min-h-[65px] items-center justify-center" aria-label={t('auth.turnstileAria')} />
    </>
  );
  return { widget, token, ready: !siteKey || Boolean(token), blocked, reset, reveal };
}
