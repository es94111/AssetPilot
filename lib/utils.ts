import { type ClassValue, clsx } from 'clsx';
import { extendTailwindMerge } from 'tailwind-merge';

// 認得 app/globals.css 自訂的名稱，後面寫的 class 才能蓋掉前面的。
const twMerge = extendTailwindMerge<'type'>({
  extend: {
    theme: {
      radius: ['tag', 'control', 'card', 'sheet', 'pill'],
      container: ['content', 'form', 'wide', 'panel'],
      spacing: ['sidebar', 'rail', 'topbar', 'touch', 'row-phone', 'row-desktop'],
      breakpoint: ['tablet', 'desktop'],
      ease: ['ui'],
    },
    classGroups: {
      shadow: [{ shadow: ['card', 'float'] }],
      type: [{ type: ['hero', 'hero-mobile', 'amount-large', 'amount-mid', 'title', 'section', 'row', 'amount-row', 'body', 'sub', 'tiny'] }],
    },
  },
});

export function cn(...inputs: ClassValue[]) {
  return twMerge(clsx(inputs));
}
