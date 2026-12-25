'use client';

import { useEffect, useState, type ComponentType } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useToast } from '@/components/ui/Toast';
import type { TransactionFormProps } from './TransactionForm';
// 樣式不能跟著延後載入：載入的那一刻 React 會壓住整個畫面的更新，正在別處打的字會被改回去。
import './form.css';

type Form = ComponentType<TransactionFormProps>;

/** 載入過就留著，登出再登入也直接用。 */
let loaded: Form | null = null;
const load = () => import('./TransactionForm').then((module) => (loaded = module.default));

/**
 * 記一筆與編輯交易的表單。程式不小，所以頁面先顯示，閒下來再載入；還沒載入就按了，載好馬上打開。
 */
export default function LazyTransactionForm(props: TransactionFormProps) {
  const { t } = useT();
  const show = useToast();
  const [Form, setForm] = useState(() => loaded);
  const { open, onClose } = props;

  useEffect(() => {
    if (Form) return;
    let gone = false;
    const get = () => load().then(
      (form) => { if (!gone) setForm(() => form); },
      () => { // 連不上網路，或網站剛更新過
        if (gone || !open) return;
        show(t('ui.add.notReady'), 'error');
        onClose();
      },
    );
    const cancel = () => { gone = true; };
    if (open) {
      void get();
      return cancel;
    }
    const idle = window.requestIdleCallback?.(() => void get(), { timeout: 3000 });
    const timer = idle === undefined ? window.setTimeout(() => void get(), 800) : 0; // Safari 沒有 requestIdleCallback
    return () => {
      cancel();
      if (idle !== undefined) window.cancelIdleCallback(idle);
      window.clearTimeout(timer);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps -- 只在打開或載好時重來
  }, [Form, open]);

  return Form ? <Form {...props} /> : null;
}
