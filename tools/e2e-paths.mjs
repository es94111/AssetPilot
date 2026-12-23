// 瀏覽器測試的暫存檔位置。tools/e2e-server.mjs 建置，tests/e2e 使用。
import path from 'node:path';

const root = path.resolve(import.meta.dirname, '..');
const exe = process.platform === 'win32' ? '.exe' : '';

export const e2eDir = path.join(root, '.next', 'e2e');
export const serverBinary = path.join(e2eDir, `assetpilot${exe}`);
export const testkitBinary = path.join(e2eDir, `testkit${exe}`);
