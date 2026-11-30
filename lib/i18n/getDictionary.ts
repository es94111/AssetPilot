import { zhTW, type Dictionary } from './dictionaries/zh-TW';
import { createTranslator, type TranslateFn } from './translate';

const translator = createTranslator(zhTW);

export function getDictionary(): Dictionary {
  return zhTW;
}

export function getTranslator(): TranslateFn {
  return translator;
}
