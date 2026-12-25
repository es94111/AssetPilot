'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { apiFetch } from '@/lib/clientApi';
import { useHomeData } from '../../home/useHomeData';
import { readAgent } from '../shared/device';
import { pushState, type PushDevice } from './pushState';

const canPush = () => 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;
const onAppleTouch = () => ['iPhone', 'iPad'].includes(readAgent(navigator.userAgent, navigator.maxTouchPoints).system);

/** 瀏覽器自己留著的訂閱。沒有註冊過或不支援時是 null。 */
export async function localPush(): Promise<PushSubscription | null> {
  if (!canPush()) return null;
  const registration = await navigator.serviceWorker.getRegistration('/');
  return await registration?.pushManager.getSubscription() ?? null;
}

/** 推播的公鑰、裝置清單與這台裝置的狀態。 */
export function usePush() {
  const config = useHomeData<{ enabled?: boolean; publicKey?: string }>('/api/push/public-key');
  const [list, setList] = useState<{ devices: PushDevice[] | null; error: unknown; loading: boolean }>({ devices: null, error: null, loading: true });
  const [browser, setBrowser] = useState({ supported: true, needsInstall: false, permission: 'default' });
  const request = useRef(0);

  const look = useCallback(() => {
    const supported = canPush();
    setBrowser({ supported, needsInstall: !supported && onAppleTouch(), permission: supported ? Notification.permission : 'default' });
  }, []);
  const reload = useCallback(async () => {
    const current = ++request.current;
    look();
    setList((old) => ({ ...old, loading: true }));
    try {
      const endpoint = (await localPush().catch(() => null))?.endpoint;
      const data = await apiFetch('/api/push/subscriptions', { headers: endpoint ? { 'x-push-endpoint': endpoint } : undefined });
      if (current === request.current) setList({ devices: data.subscriptions ?? [], error: null, loading: false });
    } catch (error) {
      if (current === request.current) setList((old) => ({ ...old, error, loading: false }));
    }
  }, [look]);

  useEffect(() => {
    void reload();
    // 到瀏覽器設定改完再回來時，跟著更新。
    window.addEventListener('focus', look);
    window.addEventListener('online', reload);
    return () => {
      request.current += 1;
      window.removeEventListener('focus', look);
      window.removeEventListener('online', reload);
    };
  }, [look, reload]);

  const { reload: reloadConfig } = config;
  return {
    ...list, publicKey: config.data?.publicKey ?? '', look,
    state: pushState({ open: config.data ? Boolean(config.data.enabled && config.data.publicKey) : null, failed: Boolean((config.error && !config.data) || (list.error && !list.devices)), devices: list.devices, ...browser }),
    reload: useCallback(() => { reloadConfig(); void reload(); }, [reload, reloadConfig]),
  };
}

function keyBytes(base64Url: string): Uint8Array<ArrayBuffer> {
  const base64 = (base64Url + '='.repeat((4 - (base64Url.length % 4)) % 4)).replace(/-/g, '+').replace(/_/g, '/');
  const raw = window.atob(base64);
  const bytes = new Uint8Array(new ArrayBuffer(raw.length));
  for (let i = 0; i < raw.length; i += 1) bytes[i] = raw.charCodeAt(i);
  return bytes;
}

/** 向瀏覽器登記。以前用另一把公鑰登記過時，先取消再登記一次。 */
export async function subscribeHere(publicKey: string): Promise<PushSubscription> {
  await navigator.serviceWorker.register('/sw.js');
  const registration = await navigator.serviceWorker.ready;
  const options = { userVisibleOnly: true, applicationServerKey: keyBytes(publicKey) };
  try {
    return await registration.pushManager.subscribe(options);
  } catch (error) {
    if ((error as Error)?.name !== 'InvalidStateError') throw error;
    await (await registration.pushManager.getSubscription())?.unsubscribe();
    return registration.pushManager.subscribe(options);
  }
}
