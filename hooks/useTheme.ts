'use client';
import { useState, useEffect, useCallback } from 'react';
import { crossfade } from '@/lib/motion';
import { darkFrameColor, frameColorId, lightFrameColor } from '@/lib/themeScript';

export type Theme = 'light' | 'dark' | 'system';

export function useTheme() {
  const [theme, setThemeState] = useState<Theme | null>(null);

  const applyTheme = useCallback((t: Theme) => {
    const prefersDark = window.matchMedia('(prefers-color-scheme: dark)').matches;
    const isDark = t === 'dark' || (t === 'system' && prefersDark);
    document.documentElement.classList.toggle('dark-mode', isDark);
    document.documentElement.style.colorScheme = isDark ? 'dark' : 'light';
    const frameColor = isDark ? darkFrameColor : lightFrameColor;
    document.getElementById(frameColorId)?.setAttribute('content', frameColor);
  }, []);

  useEffect(() => {
    setThemeState((localStorage.getItem('theme') as Theme) || 'system');
  }, []);

  // 第一次的顏色由 <head> 的腳本處理，換的時候由 setTheme 處理，這裡只跟著系統變。
  useEffect(() => {
    if (theme !== 'system') return;
    const mq = window.matchMedia('(prefers-color-scheme: dark)');
    const handler = () => applyTheme('system');
    mq.addEventListener('change', handler);
    return () => mq.removeEventListener('change', handler);
  }, [theme, applyTheme]);

  const setTheme = useCallback((t: Theme) => {
    localStorage.setItem('theme', t);
    setThemeState(t); // 選項馬上打勾，不等動畫
    crossfade(() => applyTheme(t));
  }, [applyTheme]);

  return { theme: theme || 'system', setTheme };
}
