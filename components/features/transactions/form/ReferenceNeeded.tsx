'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Note } from '../../data-transfer/Note';

/**
 * 帳戶和分類還沒讀到，這時存下去會變成沒有帳戶，所以先擋著。讀不到時馬上說；
 * 只是還在讀，等按了「存」才說。讀到後呼叫端不再放這一段，它就消失。
 */
export function ReferenceNeeded({ failed, asked, onRetry }: { failed: boolean; asked: boolean; onRetry: () => void }) {
  const { t } = useT();
  if (failed) return <Note tone="warn" role="alert" action={<Button type="button" variant="outline" size="sm" onClick={onRetry}>{t('ui.core.tryAgain')}</Button>}>{t('ui.add.loadFailed')}</Note>;
  return asked ? <Note role="status">{t('ui.add.stillLoading')}</Note> : null;
}
