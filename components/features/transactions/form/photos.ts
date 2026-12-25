import { MAX_PHOTOS } from '../list/photos';

/** 讀取檔案為 base64（不含 data: 前綴），供收據辨識使用。 */
export async function fileToBase64(file: File): Promise<string> {
  const bytes = new Uint8Array(await file.arrayBuffer());
  let binary = '';
  const chunkSize = 0x8000;
  for (let i = 0; i < bytes.length; i += chunkSize) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunkSize));
  }
  return btoa(binary);
}

const sameFile = (a: File, b: File) => a.name === b.name && a.size === b.size && a.lastModified === b.lastModified;

/** 加入照片：只收圖片，不重複，連同已經上傳的最多五張。 */
export function mergePhotos(current: File[], incoming: Iterable<File> | null, uploaded: number): File[] {
  const merged = [...current];
  for (const file of incoming ?? []) {
    if (file.type.startsWith('image/') && !merged.some((item) => sameFile(item, file))) merged.push(file);
  }
  return merged.slice(0, Math.max(0, MAX_PHOTOS - uploaded));
}
