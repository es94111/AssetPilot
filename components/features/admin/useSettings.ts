'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useToast } from '@/components/ui/Toast';
import { send, useAction } from './api';
import { API, type Settings } from './data';
import { useFresh } from './useFresh';

const same = (a: unknown, b: unknown) => JSON.stringify(a ?? null) === JSON.stringify(b ?? null);

/**
 * 系統設定分散在三區，每一區只送自己改過的欄位，才不會用舊的內容蓋掉別人剛改的另一項。
 * draft 是還沒存的修改，存失敗時留著。
 */
export function useSettings<Draft extends object>(toBody: (draft: Partial<Draft>, saved: Settings) => Partial<Record<keyof Settings, unknown>>) {
  const { t } = useT();
  const show = useToast();
  const saved = useFresh<Settings>(API.settings);
  const [draft, setDraft] = useState<Partial<Draft>>({});
  const { busy, failure, run, clear } = useAction(saved.reload);
  const body = saved.data ? toBody(draft, saved.data) : {};
  const changes = Object.fromEntries(Object.entries(body).filter(([key, value]) => !same(value, saved.data?.[key as keyof Settings])));
  return {
    saved, draft, changes, dirty: Object.keys(draft).length > 0, busy: !!busy, failure: failure?.text,
    set: (patch: Partial<Draft>) => { clear(); setDraft((before) => ({ ...before, ...patch })); },
    reset: () => { clear(); setDraft({}); },
    save: () => run('save', async () => {
      if (Object.keys(changes).length) {
        const reply = await send('PUT', API.settings, changes);
        // 伺服器會整理名單，所以用它回答的內容。只拿改過的欄位，其他的等重讀。
        saved.apply(Object.fromEntries(Object.keys(changes).map((key) => [key, reply[key]])));
      }
      setDraft({});
      show(t('ui.admin.act.saved'), 'success');
    }),
  };
}
