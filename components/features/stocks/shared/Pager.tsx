'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { SelectField } from '@/components/ui/Field';
import { PAGE_SIZES } from './records';

/** 上一頁、下一頁與每頁幾筆。只有一頁而且筆數很少時不出現。 */
export function Pager({ page, pages, size, total, onPage, onSize }: { page: number; pages: number; size: number; total: number; onPage: (page: number) => void; onSize: (size: number) => void }) {
  const { t } = useT();
  if (total <= PAGE_SIZES[0]) return null;
  return (
    <nav aria-label={t('ui.invest.list.pages')} className="flex flex-wrap items-center justify-center gap-x-4 gap-y-3">
      {pages > 1 && (
        <div className="flex flex-wrap items-center justify-center gap-3">
          <Button type="button" variant="outline" disabled={page <= 1} onClick={() => onPage(page - 1)}>{t('common.previousPage')}</Button>
          <span className="type-body tabular-nums" aria-live="polite">{t('ui.invest.list.page', { page, pages })}</span>
          <Button type="button" variant="outline" disabled={page >= pages} onClick={() => onPage(page + 1)}>{t('common.nextPage')}</Button>
        </div>
      )}
      <SelectField
        label={<span className="sr-only">{t('ui.invest.list.perPage')}</span>} className="w-36 [&>label]:mb-0!" value={size} onChange={(event) => onSize(Number(event.target.value))}
        options={PAGE_SIZES.map((count) => ({ value: count, label: t('ui.invest.list.perPageCount', { count }) }))}
      />
    </nav>
  );
}

export const readSize = (text: string | null) => ((PAGE_SIZES as readonly number[]).includes(Number(text)) ? Number(text) : 50);
