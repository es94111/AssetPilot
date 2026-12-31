'use client';

import { Check, Copy, MessageCircle } from 'lucide-react';
import { useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants } from '@/components/ui/button';
import { controlClass, FieldFrame } from '@/components/ui/Field';
import { cn } from '@/lib/utils';
import { copyText } from '../../settings/connect/copy';
import { readAgent } from '../../settings/shared/device';
import { lineShareUrl, shareUrl } from '../invites/model';

/** 電腦沒有認得這個網址的 LINE。 */
const onPhone = () => ['iPhone', 'iPad', 'Android'].includes(readAgent(navigator.userAgent, navigator.maxTouchPoints).system);

/**
 * 跟對方說一聲：一段寫好的文字，用 LINE、複製，或系統的分享傳出去。只在使用者按過按鈕之後才出現，可以直接讀瀏覽器的資訊。
 * 網址不帶權杖，寫明用哪個信箱登入，轉傳到群組也不會讓別人進來。
 */
export function ShareInvite({ ledger, email }: { ledger: string; email: string }) {
  const { t } = useT();
  const ts = (key: string, vars?: Record<string, string>) => t(`ui.ledgers.share.${key}`, vars);
  const field = useRef<HTMLTextAreaElement>(null);
  const [state, setState] = useState<'' | 'copied' | 'failed'>('');
  const text = ts('text', { ledger, email, url: shareUrl(window.location.origin) });
  const phone = onPhone();
  const copy = async () => {
    const done = await copyText(text, field.current);
    if (!done) field.current?.select();
    setState(done ? 'copied' : 'failed');
  };
  // 自己關掉分享選單不算失敗；真的打不開時改用複製。
  const share = () => navigator.share({ text }).catch((error: unknown) => (error as Error)?.name === 'AbortError' ? undefined : copy());
  return (
    <div className="grid gap-3" data-invite-share="">
      <FieldFrame label={ts('label')} error={state === 'failed' ? t('ui.api.copyFailed') : undefined}>
        {(control) => (
          <textarea
            ref={field} {...control} data-ui="" readOnly value={text} rows={5} spellCheck={false} onFocus={(event) => event.target.select()}
            className={cn(controlClass, 'field-sizing-content block resize-none border-transparent bg-surface2 text-[0.9375rem] leading-6 hover:border-transparent forced-colors:border-[CanvasText] [overflow-wrap:anywhere]')}
          />
        )}
      </FieldFrame>
      <div className="flex flex-wrap gap-2">
        {phone && <a href={lineShareUrl(text)} target="_blank" rel="noreferrer" className={buttonVariants()}><MessageCircle aria-hidden="true" strokeWidth={1.75} />{ts('line')}</a>}
        <Button type="button" variant={phone ? 'outline' : 'default'} onClick={copy}>{state === 'copied' ? <Check aria-hidden="true" /> : <Copy aria-hidden="true" strokeWidth={1.75} />}{ts('copy')}</Button>
        {typeof navigator.share === 'function' && <Button type="button" variant="ghost" onClick={share}>{ts('more')}</Button>}
      </div>
      <p role="status" className="type-body font-medium empty:hidden">{state === 'copied' ? ts('copied') : ''}</p>
      <p className="type-sub text-pretty text-text2">{ts('safe')}</p>
    </div>
  );
}
