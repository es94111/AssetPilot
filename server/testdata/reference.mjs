// 參考版本：最後一個含 Node 伺服器的提交，標準答案、對照測試與雙站比對都用它。
// 由 tools/node-reference.mjs 準備，之後不再更新。
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const repository = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
export const defaultReference = path.join(repository, '.node-reference');
/** 準備完成後寫在 node_modules 裡，內容是提交與套件鎖檔的摘要。internal/noderef 也讀這個檔案。 */
export const marker = path.join('node_modules', '.assetpilot-reference');

/** 參考版本的資料夾。找不到就停止並說明怎麼取得，不會略過。 */
export function referenceDir() {
  // Go 測試以參考版本為工作目錄，而且只傳入必要的環境變數。
  const cwd = process.cwd();
  const dir = process.env.NODE_REFERENCE_DIR ? path.resolve(process.env.NODE_REFERENCE_DIR)
    : existsSync(path.join(cwd, marker)) ? cwd : defaultReference;
  if (!existsSync(path.join(dir, marker))) {
    throw new Error(`找不到 Node 參考版本：${dir}\n`
      + '請在儲存庫根目錄執行 node tools/node-reference.mjs，或用 NODE_REFERENCE_DIR 指定已經準備好的資料夾。');
  }
  return dir;
}

export const referenceCommit = (dir = referenceDir()) => readFileSync(path.join(dir, marker), 'utf8').split('\n')[0];
