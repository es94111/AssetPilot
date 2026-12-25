'use client';

import { Check, Copy } from 'lucide-react';
import { useRef, useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { controlClass, FieldFrame } from '@/components/ui/Field';
import { cn } from '@/lib/utils';
import { copyText } from './copy';

/** 一段要帶走的文字加上複製按鈕。複製失敗時會先選起來，讓人自己複製。 */
export function CopyField({ label, value, hint, onResult, solid }: { label: string; value: string; hint?: ReactNode; onResult?: (copied: boolean) => void; solid?: boolean }) {
  const { t } = useT();
  const field = useRef<HTMLTextAreaElement>(null);
  const [state, setState] = useState<'' | 'copied' | 'failed'>('');
  const copy = async () => {
    const done = await copyText(value, field.current);
    if (!done) field.current?.select();
    setState(done ? 'copied' : 'failed');
    onResult?.(done);
  };
  return (
    <FieldFrame label={label} hint={hint} error={state === 'failed' ? t('ui.api.copyFailed') : undefined}>
      {(control) => (
        <div className="flex flex-wrap gap-2">
          <textarea
            ref={field} {...control} data-ui="" readOnly value={value} rows={1} spellCheck={false} autoComplete="off" onFocus={(event) => event.target.select()}
            className={cn(controlClass, 'field-sizing-content min-w-0 flex-1 basis-56 resize-none font-mono text-sm [overflow-wrap:anywhere]')}
          />
          <Button type="button" variant={solid ? 'default' : 'outline'} className="max-tablet:grow" aria-label={`${t(state === 'copied' ? 'ui.api.copied' : 'ui.api.copy')}：${label}`} onClick={copy}>
            {state === 'copied' ? <Check aria-hidden="true" /> : <Copy aria-hidden="true" strokeWidth={1.75} />}{t(state === 'copied' ? 'ui.api.copied' : 'ui.api.copy')}
          </Button>
          <span role="status" className="sr-only">{state === 'copied' ? t('ui.api.copied') : ''}</span>
        </div>
      )}
    </FieldFrame>
  );
}
