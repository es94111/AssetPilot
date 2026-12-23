// 外部服務的替身，在隔離網路的容器裡執行。回應固定，Node 站與 Go 站得到完全相同的內容。
// :443 依主機名稱回應，:8080 回報每個主機被呼叫的次數。
import { readFileSync } from 'node:fs';
import http from 'node:http';
import https from 'node:https';

const counts = {};
const json = (res, body, status = 200) => {
  const text = JSON.stringify(body);
  res.writeHead(status, { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(text) });
  res.end(text);
};
const seed = (text) => [...text].reduce((n, c) => (n * 31 + c.charCodeAt(0)) % 9973, 7);

function yahoo(url, res) {
  const symbol = decodeURIComponent(url.pathname.split('/').at(-1));
  const from = Number(url.searchParams.get('period1')) || Date.now() / 1000 - 5 * 86400;
  const to = Number(url.searchParams.get('period2')) || Date.now() / 1000;
  const base = 50 + (seed(symbol) % 200);
  const timestamp = [];
  const close = [];
  for (let day = Math.floor(from / 86400) + 1; day * 86400 <= Math.min(to, Date.now() / 1000); day++) {
    if ([0, 6].includes(new Date(day * 86400000).getUTCDay())) continue;
    timestamp.push(day * 86400 + 52200);
    close.push(Math.round((base + 10 * Math.sin(day / 20)) * 100) / 100);
  }
  const last = close.at(-1) ?? base;
  json(res, { chart: { error: null, result: [{
    meta: { symbol, currency: 'USD', regularMarketPrice: last, chartPreviousClose: last, regularMarketTime: timestamp.at(-1), exchangeTimezoneName: 'America/New_York', gmtoffset: -18000 },
    timestamp, events: {}, indicators: { quote: [{ close, open: close, high: close, low: close, volume: close.map(() => 1000) }], adjclose: [{ adjclose: close }] },
  }] } });
}

// taiwan 回應證交所某個月的大盤或個股每日成交，週一到週五都有開市。
function taiwan(url, res) {
  const date = url.searchParams.get('date') || '';
  const base = 50 + (seed(url.searchParams.get('stockNo') || '') % 200);
  const data = [];
  for (let day = Date.UTC(+date.slice(0, 4), +date.slice(4, 6) - 1, 1); new Date(day).getUTCMonth() === +date.slice(4, 6) - 1 && day <= Date.now(); day += 86400000) {
    const at = new Date(day);
    if ([0, 6].includes(at.getUTCDay())) continue;
    const price = (base + at.getUTCDate() / 10).toFixed(2);
    data.push([`${at.getUTCFullYear() - 1911}/${String(at.getUTCMonth() + 1).padStart(2, '0')}/${String(at.getUTCDate()).padStart(2, '0')}`,
      '1,000,000', '100,000,000', price, price, price, price, '0.00', '1,000']);
  }
  json(res, { stat: data.length ? 'OK' : '很抱歉，沒有符合條件的資料!', fields: ['日期', '成交股數', '成交金額', '開盤價', '最高價', '最低價', '收盤價', '漲跌價差', '成交筆數'], data });
}

function answer(req, res) {
  const host = (req.headers.host || '').split(':')[0];
  counts[host] = (counts[host] || 0) + 1;
  const url = new URL(req.url, 'https://' + host);
  if (host.endsWith('.mega.io')) { // 物件儲存交給真的 S3 相容服務，簽章包含主機名稱，所以標頭原樣送出
    const forward = http.request({ host: 's3store', port: 7070, method: req.method, path: req.url, headers: req.headers }, (from) => {
      res.writeHead(from.statusCode, from.headers);
      from.pipe(res);
    });
    forward.on('error', () => res.destroy());
    req.pipe(forward);
    return;
  }
  req.resume();
  req.on('end', () => {
    if (host === 'query1.finance.yahoo.com') return yahoo(url, res);
    if (host === 'mis.twse.com.tw') {
      const code = /_(.+)\.tw/.exec(url.searchParams.get('ex_ch') || '')?.[1] || '';
      return json(res, { msgArray: [{ c: code, n: '測試 ' + code, z: '101.5', y: '100', d: '20261223', t: '13:30:00' }] });
    }
    if (/\/(FMTQIK|STOCK_DAY)$/.test(url.pathname)) return taiwan(url, res);
    if (host.endsWith('.com.tw')) return json(res, url.pathname.includes('openapi') || host.startsWith('openapi') ? [] : { stat: 'OK', data: [] });
    if (host === 'updates.push.services.mozilla.com') return json(res, {}, 201);
    if (host === 'api.resend.com') return json(res, { id: 'mail-' + counts[host] });
    if (host === 'ipinfo.io') return json(res, { country: 'TW' });
    if (host === 'hooks.example.com') return json(res, { ok: true });
    return json(res, {});
  });
}

https.createServer({ cert: readFileSync('/certs/server.pem'), key: readFileSync('/certs/server.key'), keepAliveTimeout: 60000 }, answer).listen(443);
http.createServer((req, res) => json(res, counts)).listen(8080);
