'use client';

import { useCallback, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useToast } from '@/components/ui/Toast';
import { apiPut } from '@/lib/clientApi';

/** 這次打開網頁收起來的引導卡。伺服器也會記住，下一次讀首頁就不再給。 */
let kept: ReadonlySet<string> = new Set();

/** 收起首頁的引導卡。馬上收，存不進去就放回來。reload 重讀首頁：收起來以後讀到的已經沒有卡片，放回來時要再讀一次。 */
export function usePutAway(reload: () => void) {
  const { t } = useT();
  const toast = useToast();
  const [away, setAway] = useState(kept);

  const change = useCallback((name: string, putAway: boolean) => {
    const set = (on: boolean) => {
      const next = new Set(kept);
      if (on) next.add(name); else next.delete(name);
      kept = next;
      setAway(next);
    };
    set(putAway);
    return apiPut('/api/user/settings/start', { name, putAway }).then(() => { if (!putAway) reload(); return true; }, () => {
      set(!putAway);
      if (putAway) toast(t('ui.start.notKept'), 'error');
      else toast(t('ui.start.notBack'), 'error', { action: { label: t('ui.core.tryAgain'), onClick: () => void change(name, false) } });
      return false;
    });
  }, [reload, t, toast]);

  /** quiet 是看完了，不必再說一次收起來了。 */
  const putAway = useCallback(async (name: string, quiet = false) => {
    if (await change(name, true) && !quiet) toast(t('ui.start.hidden'), 'success', { action: { label: t('ui.home.edit.undo'), onClick: () => void change(name, false) } });
  }, [change, t, toast]);

  return { away, putAway };
}
