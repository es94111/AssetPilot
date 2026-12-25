'use client';

import { useCallback, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useToast } from '@/components/ui/Toast';
import { apiPut, isNetworkError } from '@/lib/clientApi';
import { normalizeHomeLayout, sameLayout, type HomeLayout } from '@/lib/dashboardPreferences';
import type { HomeData } from '@/types/api';

/** 在這個網頁改過的設定。at 是伺服器存好的時間，還在存時是 Infinity。 */
interface Choice { layout: HomeLayout; at: number }
let choice: Choice | null = null;
let saving: Promise<unknown> = Promise.resolve();
let last = 0;
/** 連續改好幾次時，伺服器上確定存好的是哪一份。 */
let confirmed: HomeLayout | null = null;

/** 首頁的模組開關與順序。改了馬上生效並存到伺服器，存不進去就退回原本的樣子。 */
export function useHomeLayout(home: HomeData | null, started: number) {
  const { t } = useT();
  const toast = useToast();
  const [local, setLocal] = useState(choice);
  // 這份內容是存好之後才查的，就用伺服器的，其他裝置改的才看得到。
  const layout = local && !(started > local.at) ? local.layout : normalizeHomeLayout(home?.layout);

  const put = useCallback((next: HomeLayout, before: HomeLayout, done: () => void) => {
    const mine = ++last;
    const set = (value: Choice) => { choice = value; setLocal(value); };
    confirmed ??= before;
    set({ layout: next, at: Infinity });
    // 一次存一個，連續按的時候最後按的才會留下來。
    saving = saving.then(() => apiPut('/api/user/settings/home', next)).then(() => {
      confirmed = next;
      if (mine !== last) return;
      set({ layout: next, at: Date.now() });
      done();
    }, (error: unknown) => {
      if (mine !== last) return;
      set({ layout: confirmed ?? before, at: Date.now() });
      toast(t(isNetworkError(error) ? 'ui.home.edit.offline' : 'ui.home.edit.failed'), 'error');
    }).then(() => { if (mine === last) confirmed = null; });
  }, [t, toast]);

  const save = useCallback((next: HomeLayout) => {
    if (sameLayout(next, layout)) return;
    const undo = () => put(layout, next, () => toast(t('ui.home.edit.undone'), 'success'));
    put(next, layout, () => toast(t('ui.home.edit.saved'), 'success', { action: { label: t('ui.home.edit.undo'), onClick: undo } }));
  }, [layout, put, t, toast]);

  return { layout, save };
}
