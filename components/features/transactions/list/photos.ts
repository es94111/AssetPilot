import { getActiveLedgerHeaders } from '@/lib/clientApi';

// 上傳前先縮小：長邊最多 1600，JPEG 品質 0.8。只用瀏覽器的 Canvas。
const MAX_EDGE = 1600;
const JPEG_QUALITY = 0.8;

export const MAX_PHOTOS = 5;

async function compress(file: File): Promise<File> {
  if (!file.type.startsWith('image/') || file.type === 'image/gif' || file.type === 'image/svg+xml') return file;
  if (typeof createImageBitmap !== 'function') return file;
  try {
    const bitmap = await createImageBitmap(file, { imageOrientation: 'from-image' });
    const scale = Math.min(1, MAX_EDGE / Math.max(bitmap.width, bitmap.height));
    const canvas = document.createElement('canvas');
    canvas.width = Math.max(1, Math.round(bitmap.width * scale));
    canvas.height = Math.max(1, Math.round(bitmap.height * scale));
    canvas.getContext('2d')?.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    bitmap.close();
    const blob = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, 'image/jpeg', JPEG_QUALITY));
    if (!blob || blob.size >= file.size) return file; // 沒有變小就用原檔
    return new File([blob], `${file.name.replace(/\.\w+$/, '')}.jpg`, { type: 'image/jpeg', lastModified: file.lastModified });
  } catch {
    return file; // 縮圖失敗時照樣上傳原檔
  }
}

/** 把照片加到一筆交易。失敗時丟出伺服器的說明，沒有說明就用 fallback。 */
export async function uploadPhotos(transactionId: string, files: File[], fallback: string) {
  const data = new FormData();
  for (const file of await Promise.all(files.map(compress))) data.append('photos', file);
  const response = await fetch(`/api/transactions/${transactionId}/attachments`, {
    method: 'POST', credentials: 'include', headers: getActiveLedgerHeaders(), body: data,
  });
  const payload = await response.json().catch(() => null);
  // 200 但不是 JSON，多半是公共 Wi-Fi 的登入頁，照片沒有傳上去。
  if (!response.ok || !payload) throw new Error(payload?.error || `${fallback} (HTTP ${response.status})`);
}
