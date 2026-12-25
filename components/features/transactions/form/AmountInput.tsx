'use client';

import {
  useEffect, useImperativeHandle, useLayoutEffect, useReducer, useRef, useState, type ComponentPropsWithoutRef, type CSSProperties, type Ref,
} from 'react';
import { editAmount, eraseBefore, formatAmount, normalizeAmount } from '@/lib/amountExpression';

export interface AmountHandle {
  focus: () => void;
  /** 自製鍵盤按下的鍵：0～9、00、.、+−×÷，back 是退格，clear 是清空。 */
  press: (key: string) => void;
}

type Props = Omit<ComponentPropsWithoutRef<'input'>, 'value' | 'onChange'> & {
  ref?: Ref<AmountHandle>;
  /** 沒有千分位的算式。 */
  value: string;
  onChange: (expression: string) => void;
};

/** 金額輸入框。千分位即時顯示，可以打算式，游標不會亂跳。 */
export function AmountInput({ ref, value, onChange, style, ...input }: Props) {
  const box = useRef<HTMLInputElement>(null);
  const caret = useRef<number | null>(null);
  // 注音選字途中不能動輸入框的內容。
  const [composing, setComposing] = useState<string | null>(null);
  const [version, redraw] = useReducer((count: number) => count + 1, 0);
  const text = formatAmount(value);

  useLayoutEffect(() => {
    const element = box.current;
    if (caret.current === null || !element) return;
    if (document.activeElement === element) element.setSelectionRange(caret.current, caret.current);
    caret.current = null;
  }, [text, version]);

  // 很長的算式：沒有游標時看得到最後打的。
  useEffect(() => {
    const element = box.current;
    if (element && document.activeElement !== element) element.scrollLeft = element.scrollWidth;
  }, [text]);

  const apply = (raw: string, position: number) => {
    const next = editAmount(raw, position);
    caret.current = next.caret;
    redraw();
    if (next.expression !== value) onChange(next.expression);
  };

  /** 只刪到逗號或空格時，改刪它旁邊的數字，不然會按不動。 */
  const typed = (raw: string, position: number, forward: boolean) => {
    if (raw.length < text.length && normalizeAmount(raw) === value) {
      if (forward) apply(raw.slice(0, position) + raw.slice(position + 1), position);
      else {
        const next = eraseBefore(raw, position, position);
        apply(next.text, next.caret);
      }
      return;
    }
    apply(raw, position);
  };

  useImperativeHandle(ref, () => ({
    focus: () => box.current?.focus({ preventScroll: true }),
    press(key) {
      const element = box.current;
      const focused = !!element && document.activeElement === element;
      const start = focused ? element.selectionStart ?? text.length : text.length;
      const end = focused ? element.selectionEnd ?? start : start;
      if (key === 'clear') {
        apply('', 0);
      } else if (key === 'back') {
        const next = eraseBefore(text, start, end);
        apply(next.text, next.caret);
      } else {
        apply(text.slice(0, start) + key + text.slice(end), start + key.length);
      }
    },
  }));

  return (
    <input
      {...input}
      ref={box}
      data-ui=""
      type="text"
      autoComplete="off"
      spellCheck={false}
      placeholder="0"
      value={composing ?? text}
      style={{ ...style, '--chars': Math.max(text.length, 1) } as CSSProperties}
      onChange={(event) => {
        const native = event.nativeEvent as InputEvent;
        if (native.isComposing) setComposing(event.target.value);
        else typed(event.target.value, event.target.selectionStart ?? event.target.value.length, native.inputType === 'deleteContentForward');
      }}
      onCompositionEnd={(event) => {
        setComposing(null);
        apply(event.currentTarget.value, event.currentTarget.selectionStart ?? event.currentTarget.value.length);
      }}
    />
  );
}
