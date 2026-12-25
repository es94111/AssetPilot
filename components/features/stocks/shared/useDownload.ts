'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useToast } from '@/components/ui/Toast';
import { getActiveLedgerHeaders, isNetworkError, loginUrl } from '@/lib/clientApi';

/** 下載伺服器做好的檔案。失敗時說原因，不會打開一頁錯誤代碼。 */
export function useDownload() {
  const { t } = useT();
  const show = useToast();
  const [busy, setBusy] = useState(false);
  async function download(url: string) {
    if (busy) return;
    setBusy(true);
    try {
      const reply = await fetch(url, { credentials: 'include', cache: 'no-store', headers: getActiveLedgerHeaders() });
      if (reply.status === 401) { window.location.href = loginUrl(); return; }
      const name = /filename="?([^";]+)"?/i.exec(reply.headers.get('content-disposition') ?? '')?.[1];
      if (!reply.ok || !name) {
        const body = await reply.json().catch(() => null) as { message?: unknown; error?: unknown } | null;
        const reason = [body?.message, body?.error].find((text): text is string => typeof text === 'string' && /[\u4e00-\u9fff]/.test(text));
        show(reason ?? t('ui.invest.list.exportFailed'), 'error');
        return;
      }
      const href = URL.createObjectURL(await reply.blob());
      const link = Object.assign(document.createElement('a'), { href, download: name });
      document.body.append(link);
      link.click();
      link.remove();
      setTimeout(() => URL.revokeObjectURL(href), 1000);
      show(t('ui.invest.list.exported'), 'success');
    } catch (error) {
      show(t(isNetworkError(error) ? 'ui.invest.list.exportOffline' : 'ui.invest.list.exportFailed'), 'error');
    } finally {
      setBusy(false);
    }
  }
  return { busy, download };
}
