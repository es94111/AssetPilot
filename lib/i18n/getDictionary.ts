import { zhTW } from './dictionaries/zh-TW';
import { createTranslator, type TranslateFn } from './translate';

const translator = createTranslator(zhTW);

/** 伺服器元件（輸出靜態網頁時）用的文字。畫面元件用 useT()。 */
export function getTranslator(): TranslateFn {
  return translator;
}
