'use client';

import { useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { notifyDataChanged } from '@/lib/clientApi';
import { EditConflict, saveEdit, type EditTarget } from '@/lib/saveEdit';
import { isUnsure, Refused, type LedgerApi } from '@/lib/saveOnce';

/** 修改既有的一筆。別的地方剛改過時 conflict 是帳上現在的內容，交給 ConflictDialog 讓使用者選。 */
export function useEdit<Row extends { id: string; updatedAt?: number | null }>({ api, url, opened, scope }: { api: LedgerApi; url: string; opened: Row | null; scope: string }) {
  const { t } = useT();
  const [base, setBase] = useState(opened);
  const [conflict, setConflict] = useState<Row | null>(null);
  const sent = useRef<readonly unknown[] | null>(null);

  /** against 是剛選了「存我改的」時，已經看過的那一版。 */
  async function save(body: object, wanted: readonly unknown[], contents: EditTarget<Row>['contents'], against = base!) {
    try {
      await saveEdit({ api, url, base: against, contents, sent: sent.current }, body, wanted);
    } catch (error) {
      if (error instanceof EditConflict) {
        setConflict(error.latest as Row);
        notifyDataChanged(scope);
        throw new Refused(t('ui.add.conflictTitle'));
      }
      if (isUnsure(error)) sent.current = wanted;
      throw error;
    }
  }
  /** 看過現在的內容了，之後以它為準。 */
  const accept = () => {
    setBase(conflict);
    setConflict(null);
    return conflict!;
  };
  return { base, conflict, save, accept, dismiss: () => setConflict(null) };
}
