import { errorText } from '@/lib/clientApi';

export interface BackupReply { error?: string; message?: string; code?: string; bucket?: string; key?: string; beforeRestorePath?: string }
export const withPassphrase = (passphrase: string): RequestInit => ({ method: 'POST', credentials: 'include', cache: 'no-store', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ passphrase }) });
/** 伺服器會說明是備份檔的哪裡有問題、資料庫為什麼不能寫入，直接顯示。 */
export const backupError = (status: number, data: BackupReply, tooLarge: string, fallback: string) => (status === 413 ? tooLarge : errorText(data, status, fallback));
