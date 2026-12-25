'use client';

import { useT } from '@/components/i18n/I18nProvider';
import DeleteDialog from '../list/DeleteDialog';
import { createNamer, type Category, type Tx } from '../list/model';
import type { TransactionFormModel } from './useTransactionForm';

/** 從編輯畫面刪除。和交易頁用同一個確認視窗，寫的是帳上原本的內容，不是畫面上改到一半的。 */
export function EditDelete({ form, tx, onClose, onDeleted }: { form: TransactionFormModel; tx: Tx; onClose: () => void; onDeleted: () => void }) {
  const { t } = useT();
  const { accounts, categories, tags } = form.data;
  const nameOf = createNamer(form.status === 'ready' ? { accounts, categories: categories as Category[], tags: tags as never[] } : null, {
    transfer: t('ui.tx.type.transfer'), uncategorized: t('ui.tx.uncategorized'), noAccount: t('ui.tx.noAccount'),
  });
  return <DeleteDialog tx={tx} names={nameOf(tx)} today={form.today} onClose={onClose} onDeleted={onDeleted} />;
}
