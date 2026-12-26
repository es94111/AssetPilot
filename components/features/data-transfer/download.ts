import { ApiResponseError, badReply, errorText, loginUrl } from '@/lib/clientApi';

type SaveFilePickerWindow = Window & {
  showSaveFilePicker?: (options?: { suggestedName?: string; types?: Array<{ description: string; accept: Record<string, string[]> }> }) => Promise<{ createWritable: () => Promise<WritableStream<Uint8Array>> }>;
};

/**
 * 下載一個檔案。toFile 時先請人選存在哪裡，再邊收邊寫，Excel 很大時才不會先占滿記憶體。
 * 自己取消選擇時回傳 false。
 */
export async function downloadFrom(url: string, { ledgerId, toFile, name, request, message, onSaved }: {
  ledgerId?: string; toFile?: boolean; name?: string; request?: RequestInit; message?: (status: number, data: { error?: string; message?: string }) => string;
  /** 存好以後，看標頭和大小有沒有要提醒的。 */
  onSaved?: (headers: Headers, size: number) => void;
} = {}): Promise<boolean> {
  let writable: WritableStream<Uint8Array> | undefined;
  const picker = toFile ? (window as SaveFilePickerWindow).showSaveFilePicker : undefined;
  if (picker) {
    try {
      const file = await picker.call(window, { suggestedName: name, types: [{ description: 'Excel', accept: { 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': ['.xlsx'] } }] });
      writable = await file.createWritable();
    } catch (error) {
      if (error instanceof DOMException && error.name === 'AbortError') return false;
      throw error;
    }
  }
  const drop = () => writable?.abort().catch(() => undefined);
  const headers = new Headers(request?.headers);
  if (ledgerId) headers.set('x-ledger-id', ledgerId);
  let res: Response;
  try { res = await fetch(url, { credentials: 'include', ...request, headers }); } catch (error) { await drop(); throw error; }
  if (!res.ok) {
    await drop();
    if (res.status === 401) window.location.href = loginUrl();
    const data = await res.json().catch(() => ({}));
    throw new ApiResponseError(res.status, message?.(res.status, data) || errorText(data, res.status), String(data.code ?? ''));
  }
  // 公共 Wi-Fi 的登入頁也是 200，不能存成檔案說下載好了。
  if (res.headers.get('Content-Type')?.includes('text/html')) { await drop(); throw badReply(); }
  if (writable && res.body) { await res.body.pipeTo(writable); return true; }
  await drop();
  const content = await res.blob();
  const href = URL.createObjectURL(content);
  const link = document.createElement('a');
  link.href = href;
  link.download = (res.headers.get('Content-Disposition') ?? '').match(/filename="([^"]+)"/)?.[1] || name || 'download.bin';
  document.body.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(href), 1000);
  onSaved?.(res.headers, content.size);
  return true;
}
