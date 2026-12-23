// 在獨立的執行緒送出一個重操作，讀取大量回應時才不會拖慢量測其他人等待時間的那個執行緒。
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import http from 'node:http';
import { parentPort, workerData } from 'node:worker_threads';

const { url, method = 'GET', headers, bodyFile, body, keep } = workerData;
const payload = bodyFile ? readFileSync(bodyFile) : body;
const start = performance.now();
const request = http.request(url, { method, headers: { ...headers, ...(payload ? { 'Content-Length': Buffer.byteLength(payload) } : {}) } }, (res) => {
  const firstByteMs = performance.now() - start;
  const chunks = [];
  let bytes = 0;
  let lines = 0;
  res.on('data', (chunk) => {
    bytes += chunk.length;
    for (let i = chunk.indexOf(10); i >= 0; i = chunk.indexOf(10, i + 1)) lines++;
    if (keep || bytes < 65536) chunks.push(chunk);
  });
  res.on('end', () => {
    const ms = performance.now() - start;
    const content = Buffer.concat(chunks);
    parentPort.postMessage({ ms, firstByteMs, status: res.statusCode, bytes, lines,
      text: bytes < 65536 ? content.toString('utf8') : undefined, sha256: keep ? createHash('sha256').update(content).digest('hex') : undefined,
      content: keep ? content : undefined });
  });
});
request.on('error', (err) => { throw err; });
request.end(payload);
