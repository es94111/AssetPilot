// 只有 --go 模式的右站會載入。Go 站把對外的 HTTP 請求交到這裡，由同一個 Node
// 程序裡已經裝好的替身回應，兩種語言才會共用同一套模擬資料與呼叫紀錄。
import dns from 'node:dns/promises';
import { once } from 'node:events';
import { chmodSync } from 'node:fs';
import { createServer } from 'node:http';
import https from 'node:https';
import { buffer } from 'node:stream/consumers';

// 正式程式用 node:https 送出的請求（推播、通知辨識）只有 https.request 的替身認得，
// 其他都走 fetch 的替身。
function usesHTTPS(url, env) {
  if (env.PARITY_PUSH === '1') return true;
  return env.PARITY_RECOGNITION === '1' && url.href !== env.RECEIPT_OCR_ENDPOINT;
}

async function overHTTPS(url, { method, headers, body }, env) {
  let args = [url, { method, headers: Object.fromEntries(headers) }];
  if (env.PARITY_RECOGNITION === '1') {
    // 和 lib/notificationRecognitionProvider.ts 相同：先查位址，再用固定的 IP 連線。
    const [{ address, family }] = await dns.lookup(url.hostname, { all: true });
    args = [{ host: address, family, servername: url.hostname, path: url.pathname, ...args[1] }];
  }
  return new Promise((resolve, reject) => {
    const request = https.request(...args, (response) => {
      const chunks = [];
      response.on('data', (chunk) => chunks.push(chunk));
      response.on('end', () => resolve({ status: response.statusCode, headers: [], body: Buffer.concat(chunks) }));
    });
    request.on('error', reject);
    if (env.PARITY_RECOGNITION === '1') request.end(body.toString('utf8'));
    else {
      request.write(body);
      request.end();
    }
  });
}

export async function answer(call, mockedFetch, env = process.env) {
  const url = new URL(call.url);
  const body = Buffer.from(call.body ?? '', 'base64');
  if (usesHTTPS(url, env)) return overHTTPS(url, { ...call, body }, env);
  // Go 的 RoundTripper 本來就不會自動轉址。
  const response = await mockedFetch(url, {
    method: call.method, headers: call.headers, redirect: 'manual', ...(body.length ? { body } : {}),
  });
  return { status: response.status, headers: [...response.headers], body: Buffer.from(await response.arrayBuffer()) };
}

export async function installBridge(socket, mockedFetch, record) {
  const server = createServer(async (req, res) => {
    let host = 'invalid';
    let result;
    try {
      const call = JSON.parse((await buffer(req)).toString('utf8'));
      host = call.method + ' ' + new URL(call.url).host;
      const { status, headers, body } = await answer(call, mockedFetch);
      result = { status, headers, body: body.toString('base64') };
    } catch {
      // 替身已經記下 unexpected。這裡補上主機名稱，不記路徑與內容，避免帶出權杖。
      record('refused ' + host);
      result = { refused: true };
    }
    res.setHeader('Content-Type', 'application/json');
    res.end(JSON.stringify(result));
  });
  server.listen(socket);
  await once(server, 'listening');
  chmodSync(socket, 0o600);
  server.unref();
}
