import assert from 'node:assert/strict';
import { afterEach, test } from 'node:test';
import { isUnsure } from '../../components/features/data-transfer/reply';
import { sendFile, UploadCut } from '../../components/features/data-transfer/upload';

/** 瀏覽器的 XMLHttpRequest，照 script 決定發生什麼事。 */
function browser(script: (request: any) => void) {
  const seen: any[] = [];
  (globalThis as any).XMLHttpRequest = class {
    upload: any = {};
    headers: Record<string, string> = {};
    status = 0;
    response: Blob | null = null;
    constructor() { seen.push(this); }
    open(method: string, url: string) { Object.assign(this, { method, url }); }
    setRequestHeader(name: string, value: string) { this.headers[name] = value; }
    getResponseHeader() { return 'application/json'; }
    send(body: unknown) { Object.assign(this, { body }); script(this); }
  };
  return seen;
}
afterEach(() => { delete (globalThis as any).XMLHttpRequest; });
const failure = (work: Promise<unknown>) => work.then(() => { throw new Error('應該要失敗'); }, (error) => error);
const file = new Blob(['PK']);

test('檔案沒傳完就斷線，和傳完了才斷線是兩回事', async () => {
  browser((request) => request.onerror());
  const cut = await failure(sendFile('/api/account/data-bundle', file));
  assert.ok(cut instanceof UploadCut, '伺服器一定沒有做');

  browser((request) => { request.upload.onload(); request.onerror(); });
  const lost = await failure(sendFile('/api/account/data-bundle', file));
  assert.ok(!(lost instanceof UploadCut));
  assert.equal(isUnsure(lost), true, '可能已經做好了');
});

test('回應照原樣給，帶著登入與標頭', async () => {
  const seen = browser((request) => { request.upload.onload(); request.status = 413; request.response = new Blob(['{"error":"太大"}']); request.onload(); });
  const reply = await sendFile('/api/account/data-bundle', file, { 'Content-Type': 'application/octet-stream' });
  assert.equal(reply.status, 413);
  assert.deepEqual(await reply.json(), { error: '太大' });
  assert.deepEqual([seen[0].method, seen[0].url, seen[0].withCredentials, seen[0].headers, seen[0].body], ['POST', '/api/account/data-bundle', true, { 'Content-Type': 'application/octet-stream' }, file]);
});
