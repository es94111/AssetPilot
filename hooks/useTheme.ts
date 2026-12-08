'use client';
import { useState, useEffect, useCallback } from 'react';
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

  useEffect(() => {
    if (!theme) return;
    applyTheme(theme);
    if (theme !== 'system') return;
    const mq = window.matchMedia('(prefers-color-scheme: dark)');
    const handler = () => applyTheme('system');
    mq.addEventListener('change', handler);
    return () => mq.removeEventListener('change', handler);
  }, [theme, applyTheme]);

  const setTheme = useCallback((t: Theme) => {
    localStorage.setItem('theme', t);
    setThemeState(t);
  }, []);

  return { theme: theme || 'system', setTheme };
}
