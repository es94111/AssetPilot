import type { Locale } from './config';

const INTL_LOCALE_TAGS: Record<Locale, string> = {
  'zh-TW': 'zh-TW',
};

export function localeTag(locale: string): string {
  return INTL_LOCALE_TAGS[locale as Locale] ?? INTL_LOCALE_TAGS['zh-TW'];
}
