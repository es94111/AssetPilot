'use client';

import { CircleCheck, Info, TriangleAlert, X } from 'lucide-react';
import { createContext, useCallback, useContext, useEffect, useRef, useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, IconButton } from '@/components/ui/button';
import { ListMotion } from '@/components/ui/ListMotion';
import { PROGRAM_READY } from '@/lib/earlyInputScript';
import { MOTION } from '@/lib/generated/design';
import { cn } from '@/lib/utils';

export type ToastType = 'info' | 'success' | 'error';

export interface ToastOptions {
  /** 停留幾毫秒，0 是留到使用者關閉。平常不用給。 */
  duration?: number;
  /** 一顆按鈕，通常是「復原」。按了通知就會關閉。 */
  action?: { label: string; onClick: () => void };
}

/** 第三個參數可以只給毫秒數。 */
export type ShowToast = (message: string, type?: ToastType, options?: number | ToastOptions) => void;

type Item = { id: number; message: string; type: ToastType; duration: number; action?: ToastOptions['action']; /** 正在淡出，馬上就拿掉。 */ leaving?: boolean };

const SHORT = 5000;
const WITH_ACTION = 8000;
const MAX_VISIBLE = 3;
const ICONS = { info: Info, success: CircleCheck, error: TriangleAlert };
const TONES = { info: 'text-text2', success: 'text-income', error: 'text-danger' };

const ToastContext = createContext<ShowToast | null>(null);
let lastId = 0;

/** 對話框與面板用：按通知不算「點到外面」。 */
export function isInsideToast(target: EventTarget | null) {
  return target instanceof Element && target.closest('[data-ui-toasts]') !== null;
}

/**
 * 網頁問不到報讀軟體有沒有開，只能從操作方式判斷：
 * 報讀軟體按下的按鈕沒有滑鼠或手指的位置，前面也沒有按鍵。
 * 偵測到一次，之後的通知就都留到使用者自己關。
 */
function useScreenReaderGuess() {
  const found = useRef(false);
  useEffect(() => {
    let lastKey = 0;
    const onKey = () => { lastKey = performance.now(); };
    const onClick = (event: MouseEvent) => {
      if (!event.isTrusted || event.detail !== 0 || performance.now() - lastKey < 1000) return;
      // 點 <label> 時，瀏覽器會替裡面的輸入框再發一次 click，那不算。
      if (event.target instanceof HTMLInputElement) return;
      found.current = true;
    };
    window.addEventListener('keydown', onKey, true);
    window.addEventListener('keyup', onKey, true);
    window.addEventListener('click', onClick, true);
    return () => {
      window.removeEventListener('keydown', onKey, true);
      window.removeEventListener('keyup', onKey, true);
      window.removeEventListener('click', onClick, true);
    };
  }, []);
  return found;
}

function ToastItem({ item, paused, onClose }: { item: Item; paused: boolean; onClose: (id: number) => void }) {
  const { t } = useT();
  const { id, message, type, duration, action, leaving } = item;
  useEffect(() => {
    if (!duration || paused || leaving) return;
    const timer = setTimeout(() => onClose(id), duration);
    return () => clearTimeout(timer);
  }, [id, duration, paused, leaving, onClose]);

  const Icon = ICONS[type];
  return (
    <div
      role={type === 'error' ? 'alert' : 'status'}
      data-move={id} data-leaving={leaving || undefined} inert={leaving}
      className="ui-toast flex min-h-14 w-full max-w-[30rem] items-center gap-3 rounded-control border border-line bg-raised py-1 ps-4 pe-1.5 text-text shadow-float tablet:w-auto tablet:min-w-80"
    >
      <Icon aria-hidden="true" className={cn('size-5 shrink-0', TONES[type])} />
      <span className="type-body min-w-0 flex-1 py-1.5 font-medium [overflow-wrap:anywhere]">{message}</span>
      {action && (
        <Button
          type="button"
          variant="ghost"
          className="px-3 text-accent-text hover:text-accent-text"
          onClick={() => {
            onClose(id);
            action.onClick();
          }}
        >
          {action.label}
        </Button>
      )}
      <IconButton label={t('common.close')} icon={<X />} onClick={() => onClose(id)} className={action && '-ms-2'} />
    </div>
  );
}

export function ToastProvider({ children }: { children: ReactNode }) {
  const [items, setItems] = useState<Item[]>([]);
  const [held, setHeld] = useState(false);
  const [away, setAway] = useState(false);
  const screenReader = useScreenReaderGuess();

  const show = useCallback<ShowToast>((message, type = 'info', options) => {
    const { duration, action } = typeof options === 'number' ? { duration: options, action: undefined } : options ?? {};
    const usual = type === 'error' ? 0 : action ? WITH_ACTION : SHORT;
    const item: Item = {
      id: ++lastId, message, type, action, duration: screenReader.current ? 0 : duration ?? usual,
    };
    // 同一句話不重複疊；太多則時先收掉最舊的。
    setItems((old) => [...old.filter((other) => other.message !== message || other.type !== type), item].slice(-MAX_VISIBLE));
  }, [screenReader]);

  const close = useCallback((id: number) => {
    setItems((old) => old.map((item) => (item.id === id ? { ...item, leaving: true } : item)));
    setTimeout(() => setItems((old) => old.filter((item) => item.id !== id)), MOTION.exit);
    // 按掉的通知會連同焦點一起消失，不會有離開的事件，其他通知要繼續倒數。
    setHeld(false);
  }, []);

  useEffect(() => { window.dispatchEvent(new Event(PROGRAM_READY)); }, []);

  useEffect(() => {
    const onVisibility = () => setAway(document.hidden);
    document.addEventListener('visibilitychange', onVisibility);
    return () => document.removeEventListener('visibilitychange', onVisibility);
  }, []);

  return (
    <ToastContext.Provider value={show}>
      {children}
      <div
        data-ui-toasts=""
        className="ui-toasts"
        aria-live="polite"
        aria-atomic="false"
        onPointerEnter={(event) => event.pointerType === 'mouse' && setHeld(true)}
        onPointerLeave={() => setHeld(false)}
        onFocus={() => setHeld(true)}
        onBlur={(event) => !event.currentTarget.contains(event.relatedTarget) && setHeld(false)}
      >
        <ListMotion version={items.map(({ id }) => id).join()} scope="toasts" className="contents">
          {items.map((item) => <ToastItem key={item.id} item={item} paused={held || away} onClose={close} />)}
        </ListMotion>
      </div>
    </ToastContext.Provider>
  );
}

/**
 * 操作後的簡短結果：`show('已刪除', 'success', { action: { label: '復原', onClick } })`。
 * 成功與一般 5 秒、有按鈕 8 秒、錯誤留到關閉。表單哪裡填錯要寫在欄位下面，不要用通知。
 */
export function useToast() {
  const show = useContext(ToastContext);
  if (!show) throw new Error('useToast must be used inside ToastProvider');
  return show;
}
