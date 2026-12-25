'use client';

import { Monitor, Moon, Sun } from 'lucide-react';
import { useId } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useTheme, type Theme } from '@/hooks/useTheme';

const OPTIONS = [
  { value: 'light', icon: Sun },
  { value: 'dark', icon: Moon },
  { value: 'system', icon: Monitor },
] as const satisfies readonly { value: Theme; icon: unknown }[];

/** 淺色、深色、跟隨系統。只記在這台裝置。 */
export default function ThemeSwitch() {
  const { t } = useT();
  const { theme, setTheme } = useTheme();
  const name = useId();
  return (
    <fieldset className="theme-switch">
      <legend>{t('ui.shell.theme.title')}</legend>
      <div>
        {OPTIONS.map(({ value, icon: Icon }) => (
          <label key={value}>
            <input type="radio" name={name} value={value} checked={theme === value} onChange={() => setTheme(value)} />
            <Icon size={18} strokeWidth={1.75} aria-hidden="true" />
            <span>{t(`ui.shell.theme.${value}`)}</span>
          </label>
        ))}
      </div>
    </fieldset>
  );
}
