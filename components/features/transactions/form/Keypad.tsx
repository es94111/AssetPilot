'use client';

import { Delete, Divide, Minus, Plus, X } from 'lucide-react';
import { useRef, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { cn } from '@/lib/utils';

const HOLD_MS = 500;

/** 手機的數字鍵盤。沒有小數點的幣別，左下角是 00。 */
export function Keypad({ decimals, onPress }: { decimals: number; onPress: (key: string) => void }) {
  const { t } = useT();
  const hold = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const cleared = useRef(false);
  const stop = () => clearTimeout(hold.current);

  const key = (value: string, label?: string, face?: ReactNode, side = false) => (
    <button
      key={value}
      type="button"
      aria-label={label}
      className={cn('txf-key', side && 'txf-key-side')}
      // 游標留在金額裡，才能在中間插入數字。
      onPointerDown={(event) => event.preventDefault()}
      onClick={() => onPress(value)}
    >
      {face ?? value}
    </button>
  );

  return (
    <div className="txf-keys" role="group" aria-label={t('ui.add.amount')}>
      {['7', '8', '9'].map((digit) => key(digit))}
      {key('÷', t('ui.add.keyDivide'), <Divide />, true)}
      {['4', '5', '6'].map((digit) => key(digit))}
      {key('×', t('ui.add.keyMultiply'), <X />, true)}
      {['1', '2', '3'].map((digit) => key(digit))}
      {key('−', t('ui.add.keySubtract'), <Minus />, true)}
      {decimals > 0 ? key('.', t('ui.add.keyPoint')) : key('00')}
      {key('0')}
      <button
        type="button"
        aria-label={t('ui.add.keyDelete')}
        className="txf-key txf-key-side"
        onPointerDown={(event) => {
          event.preventDefault();
          cleared.current = false;
          stop();
          hold.current = setTimeout(() => { cleared.current = true; onPress('clear'); }, HOLD_MS);
        }}
        onPointerUp={stop}
        onPointerLeave={stop}
        onPointerCancel={stop}
        onContextMenu={(event) => event.preventDefault()}
        onClick={() => { if (!cleared.current) onPress('back'); cleared.current = false; }}
      >
        <Delete />
      </button>
      {key('+', t('ui.add.keyAdd'), <Plus />, true)}
    </div>
  );
}
