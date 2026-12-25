'use client';

import { useEffect, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { ApiResponseError, isNetworkError, notifyDataChanged } from '@/lib/clientApi';
import { createSaveOnce, isRefused, type NewRecord, type SaveOnce, type SaveOutcome } from './saveOnce';

export interface RecordSave {
  /** unsure：送出了，但還不知道有沒有存好。這時欄位鎖住，只能再查一次。 */
  state: 'idle' | 'saving' | 'unsure';
  message: string;
  tone: 'error' | 'warn';
  /** 有一次送出後沒收到回應，那一筆可能晚一點才存好。這時不能換成別檔股票。 */
  tied: boolean;
  recheck: () => void;
  fail: (message: string) => void;
}

/**
 * 表單的存檔。新增用 create：沒有收到回應時先查清單，不會讓人重按變兩筆，見 saveOnce.ts。
 * 修改與刪除用 change：重做一次結果相同，失敗時照實說，內容留著。
 */
export function useRecordSave(scope = 'stocks') {
  const { t } = useT();
  const [state, setState] = useState<RecordSave['state']>('idle');
  const [notice, setNotice] = useState<{ message: string; tone: RecordSave['tone'] }>({ message: '', tone: 'error' });
  const once = useRef<SaveOnce | null>(null);
  once.current ??= createSaveOnce();
  const busy = useRef(false), alive = useRef(true), unsure = useRef(false);
  const finish = useRef<(id: string, earlier: boolean) => void>(() => {});
  useEffect(() => { alive.current = true; return () => { alive.current = false; }; }, []);

  const say = (message: string, tone: RecordSave['tone'] = 'error') => setNotice({ message, tone });
  const explain = (error: unknown) => {
    if (isRefused(error)) return (error as ApiResponseError).status === 403 ? t('ui.invest.save.forbidden') : (error as Error).message;
    return t(isNetworkError(error) ? 'ui.invest.save.offline' : 'ui.invest.save.server');
  };

  async function run(work: () => Promise<void>) {
    if (busy.current) return;
    busy.current = true;
    setState('saving');
    say('');
    let next: RecordSave['state'] = 'idle';
    try {
      await work();
    } catch (error) {
      say(explain(error));
    }
    busy.current = false;
    if (unsure.current) next = 'unsure';
    if (alive.current) setState(next);
  }

  function settle(outcome: SaveOutcome) {
    unsure.current = outcome.status === 'unsure';
    if (outcome.status === 'saved') {
      notifyDataChanged(scope);
      finish.current(outcome.id, outcome.earlier);
    } else if (outcome.status === 'offline') say(t('ui.invest.save.offline'));
    else if (outcome.status === 'absent') say(t('ui.invest.save.absent'), 'warn');
    else if (outcome.status === 'changing') say(t('ui.invest.save.changeUnsure'), 'warn');
    else say(t('ui.invest.save.unsure'), 'warn');
  }

  return {
    save: {
      state, ...notice, tied: once.current.tied,
      recheck: () => void run(async () => settle(await once.current!.check())),
      fail: (message: string) => say(message),
    } satisfies RecordSave,
    create(record: NewRecord, done: (id: string, earlier: boolean) => void) {
      finish.current = done;
      return run(async () => settle(await once.current!.save(record)));
    },
    /** 新增以外的寫入。ok 用來確認回應真的是伺服器給的。 */
    change(send: () => Promise<unknown>, done: () => void, ok = (reply: unknown) => (reply as { ok?: unknown } | null)?.ok === true) {
      return run(async () => {
        const connected = navigator.onLine !== false;
        try {
          if (!ok(await send())) throw new Error('unexpected response');
        } catch (error) {
          if (isRefused(error) || (isNetworkError(error) && !connected)) throw error;
          notifyDataChanged(scope); // 可能已經改好，後面的畫面要看得到
          say(t('ui.invest.save.changeUnsure'), 'warn');
          return;
        }
        notifyDataChanged(scope);
        done();
      });
    },
  };
}
export type RecordSaver = ReturnType<typeof useRecordSave>;
