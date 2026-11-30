import {
  GENERATED_DEFAULT_LOCALE,
  GENERATED_HTML_DIR,
  GENERATED_HTML_LANG,
  GENERATED_LOCALES,
} from './generated/config.ts';

export const LOCALES = GENERATED_LOCALES;
export type Locale = (typeof LOCALES)[number];

export const DEFAULT_LOCALE: Locale = GENERATED_DEFAULT_LOCALE;
export const HTML_LANG = GENERATED_HTML_LANG;
export const HTML_DIR = GENERATED_HTML_DIR;
export const LOCALE_COOKIE = 'locale';

// 只用於舊版語系設定 API。曾接受的代碼仍有效，顯示語系一律為繁體中文。
const acceptedLocaleInputs = new Set([
  DEFAULT_LOCALE, 'zh-CN', 'en', 'es', 'ar', 'fr', 'hi', 'pt-BR', 'ru', 'ko',
]);

export function acceptsLocaleInput(value: unknown): boolean {
  return typeof value === 'string' && acceptedLocaleInputs.has(value);
}
