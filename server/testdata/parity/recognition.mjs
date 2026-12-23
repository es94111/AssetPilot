import { randomBytes } from 'node:crypto';
import dns from 'node:dns/promises';
import https from 'node:https';
import { EventEmitter } from 'node:events';
import { syncBuiltinESMExports } from 'node:module';
import { PassThrough } from 'node:stream';

const host = 'recognizer.example.test';
const imageBase64 = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
export const device = 'parity-phone';
export const recognitionEnv = {
  PARITY_RECOGNITION: '1', RECEIPT_OCR_PROVIDER: 'http', RECEIPT_OCR_ENDPOINT: 'https://' + host + '/receipt',
};

export async function seedRecognition(inputs) {
  process.env.NOTIFICATION_AI_SETTINGS_KEY = randomBytes(32).toString('hex');
  const { saveNotificationSettings, readNotificationSettings } = await import('../../../lib/notificationCaptureStore.ts');
  saveNotificationSettings({ version: 0, endpoint: 'https://' + host + '/v1', model: 'local-test', enabled: true,
    apiKey: randomBytes(24).toString('hex') });
  inputs.revision = readNotificationSettings().revision;
}

export function installRecognition(record, reject) {
  const lookup = dns.lookup;
  dns.lookup = async (name, options) => {
    if (name === '127.0.0.1') return lookup(name, options);
    if (name !== host || !options?.all) return reject();
    return [{ address: '203.0.114.21', family: 4 }];
  };
  https.request = (options, respond) => {
    if (options.host !== '203.0.114.21' || options.servername !== host || options.method !== 'POST' ||
        options.path !== '/v1/chat/completions' || !options.headers.Authorization?.startsWith('Bearer ')) return reject();
    // nosemgrep: javascript.lang.security.insecure-object-assign.insecure-object-assign -- 測試替身，合併的是固定物件，不是請求資料
    return Object.assign(new EventEmitter(), { end(body) {
      if (JSON.parse(body).model !== 'local-test' || /末四碼\s*5678/u.test(body)) return reject();
      record('notice');
      const response = Object.assign(new PassThrough(), { statusCode: 200, complete: true });
      respond(response);
      const content = JSON.stringify({ kind: 'purchase', merchant: '測試商店', amount: '75', currency: 'TWD', occurredAt: null, timeEvidence: null });
      response.end(JSON.stringify({ choices: [{ message: { content } }] }));
    } });
  };
  syncBuiltinESMExports();
  return (url, init) => {
    if (url.href !== recognitionEnv.RECEIPT_OCR_ENDPOINT || init.method !== 'POST' ||
        new Headers(init.headers).get('x-image-mime-type') !== 'image/png' ||
        Buffer.from(init.body).toString('base64') !== imageBase64) return reject();
    record('receipt');
    return Response.json({ merchant: '測試商店', amount: 75, currency: 'TWD', date: '2026-09-01' });
  };
}

export function recognition(group) {
  group('createAdminNotificationAi', 'POST', '/api/admin/notification-ai', {
    role: 'admin', anonymous: 401, viewer: 403, invalid: { invalidSession: true, status: 401 }, status: 200,
    expect: { '/success': true },
  });
  const path = '/api/app/notification-capture';
  group('updateAppNotificationCapture', 'PUT', path, {
    headers: { 'X-AssetPilot-Device-Id': device }, body: { revision: '{{revision}}' },
    anonymous: 401, viewer: 200, invalid: { body: { revision: 'previous' }, status: 409 }, status: 200,
    issued: 'notice', save: { ownerNotice: '/token' }, viewerSave: { viewerNotice: '/token' }, expect: { '/revision': '{{revision}}' },
  });
  group('createAppNotificationCaptureParse', 'POST', path + '/parse', {
    body: { sourceId: 'line-pay', title: '付款通知', body: '卡號末四碼 5678 於測試商店支付 NT$75。', receivedAt: new Date().toISOString() },
    anonymous: 401, viewer: 200, invalid: { body: {}, status: 400 }, status: 200,
    expect: { '/outcome': 'needs_review', '/draft/amount': '75', '/draft/currency': 'TWD' },
  });
  group('recognizeReceipt', 'POST', '/api/transactions/receipt-ocr', {
    shared: true, body: { imageBase64, mimeType: 'image/png' }, anonymous: 401, viewer: 403,
    invalid: { body: { attachmentId: 'absent' }, status: 400 }, status: 200,
    expect: { '/status': 'ok', '/draft/amount': 75, '/draft/merchant': '測試商店' },
  });
}
