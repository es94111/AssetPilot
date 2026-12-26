import { downloadFrom } from './download';
import { MAX_UPLOAD } from './upload';

type Translate = (key: string, values?: Record<string, string | number>) => string;

/** 下載資料包。回傳要提醒的事：有照片讀不到、檔案大到補不回去。沒有時是空字串。 */
export async function downloadBundle(t: Translate, ledgerId?: string): Promise<string> {
  const notes: string[] = [];
  await downloadFrom('/api/account/data-bundle', { ledgerId, onSaved: (headers, size) => {
    const lost = Number(headers.get('X-AssetPilot-Missing-Photos'));
    if (lost > 0) notes.push(t('ui.transfer.bundle.noPhotos', { count: lost }));
    if (size > MAX_UPLOAD) notes.push(t('ui.transfer.bundle.oversize'));
  } });
  return notes.join('');
}
