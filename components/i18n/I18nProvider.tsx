'use client';

import { DEFAULT_LOCALE, type Locale } from '@/lib/i18n/config';
import { zhTW } from '@/lib/i18n/dictionaries/zh-TW';
import { createTranslator, type TranslateFn } from '@/lib/i18n/translate';

/**
 * 畫面上的文字。字典跟著程式一起下載，瀏覽器會一直留著；
 * 不要從伺服器元件當成 props 傳進來，那樣整份字典會寫進每一個網頁檔，每次開頁都要重新下載。
 */
const value: { locale: Locale; t: TranslateFn } = { locale: DEFAULT_LOCALE, t: createTranslator(zhTW) };

export const useT = () => value;
