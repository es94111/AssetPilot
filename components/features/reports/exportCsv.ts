import { badReply, errorText, getActiveLedgerHeaders } from '@/lib/clientApi';
import type { Query } from './useReport';

/** 下載伺服器產生的 CSV。收到的不是檔案（例如公共 Wi-Fi 的登入頁）就當成失敗，不能存成報表。 */
export async function exportReport({ kind, from, to, currency }: Query) {
  const response = await fetch(`/api/reports/export?${new URLSearchParams({ type: kind, from, to, baseCurrency: currency })}`, { credentials: 'include', headers: getActiveLedgerHeaders() });
  if (!response.ok) throw new Error(errorText(await response.json().catch(() => ({})), response.status));
  if (!/csv/i.test(response.headers.get('Content-Type') ?? '')) throw badReply();
  const href = URL.createObjectURL(await response.blob());
  const link = document.createElement('a');
  link.href = href;
  link.download = (response.headers.get('Content-Disposition') ?? '').match(/filename="([^"]+)"/)?.[1] ?? 'reports.csv';
  document.body.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(href), 1000);
}
