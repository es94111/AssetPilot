'use client';
import { useSyncExternalStore } from 'react';
import { GAIN_KEY, HIDE_KEY } from '@/lib/displayPreferencesScript';

/**
 * 只記在這台裝置的顯示設定：隱藏金額、漲跌顏色。
 * 設定同時寫在 <html> 的屬性上，樣式表不必等 React 就能反應，第一個畫面不會閃出金額。
 */

export type GainColor = 'red' | 'green';

const listeners = new Set<() => void>();

function write(key: string, value: string | null) {
  try {
    if (value === null) localStorage.removeItem(key);
    else localStorage.setItem(key, value);
  } catch {
    // 瀏覽器不給存時，這次開啟期間仍然有效。
  }
}

function setAttribute(name: 'amounts' | 'gain', value: string | null) {
  if (value === null) delete document.documentElement.dataset[name];
  else document.documentElement.dataset[name] = value;
}

function onStorage(event: StorageEvent) {
  // key 是 null 代表整個清空。
  if (event.key !== null && event.key !== HIDE_KEY && event.key !== GAIN_KEY) return;
  if (event.key !== GAIN_KEY) setAttribute('amounts', event.newValue === '1' ? 'hidden' : null);
  if (event.key !== HIDE_KEY) setAttribute('gain', event.newValue === 'green' ? 'green' : null);
  listeners.forEach((listener) => listener());
}

function subscribe(listener: () => void) {
  if (listeners.size === 0) window.addEventListener('storage', onStorage);
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
    if (listeners.size === 0) window.removeEventListener('storage', onStorage);
  };
}

const readHidden = () => document.documentElement.dataset.amounts === 'hidden';
const readGain = (): GainColor => (document.documentElement.dataset.gain === 'green' ? 'green' : 'red');

function setHidden(hidden: boolean) {
  write(HIDE_KEY, hidden ? '1' : null);
  setAttribute('amounts', hidden ? 'hidden' : null);
  listeners.forEach((listener) => listener());
}

function setGain(value: GainColor) {
  write(GAIN_KEY, value === 'green' ? 'green' : null);
  setAttribute('gain', value === 'green' ? 'green' : null);
  listeners.forEach((listener) => listener());
}

/** 是否隱藏全站金額，用法和 useState 相同。其他分頁會一起變。 */
export function useHideAmounts(): [boolean, (hidden: boolean) => void] {
  return [useSyncExternalStore(subscribe, readHidden, () => false), setHidden];
}

/** 上漲用紅色（台灣習慣，預設）或綠色。顏色由 --up、--down 自動對調，元件不必判斷。 */
export function useGainColor(): [GainColor, (value: GainColor) => void] {
  return [useSyncExternalStore(subscribe, readGain, (): GainColor => 'red'), setGain];
}
