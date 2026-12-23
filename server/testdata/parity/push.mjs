import { createECDH, randomBytes } from 'node:crypto';
import { EventEmitter } from 'node:events';
import https from 'node:https';
import { syncBuiltinESMExports } from 'node:module';

// The subscription validator accepts only known browser push origins. Intercept
// node:https before Next loads so no network request to a push service is possible.
const endpoint = 'https://updates.push.services.mozilla.com/wpush/v2/parity-local';
export const otherEndpoint = endpoint + '-unused';

export function installPushSink(record, reject) {
  https.request = (target, options, respond) => {
    if (target.href !== endpoint || options.method !== 'POST') return reject();
    const headers = new Headers(options.headers);
    if (headers.get('content-encoding') !== 'aes128gcm' || !headers.get('authorization')?.startsWith('vapid ')) return reject();
    const request = new EventEmitter();
    const chunks = [];
    request.write = (chunk) => chunks.push(chunk);
    request.end = () => {
      const size = Buffer.concat(chunks).length;
      if (size <= 0 || size !== Number(headers.get('content-length'))) return reject();
      record('push');
      const response = Object.assign(new EventEmitter(), { statusCode: 201, complete: true });
      respond(response);
      queueMicrotask(() => response.emit('end'));
    };
    return request;
  };
  syncBuiltinESMExports();
}

export function push(group) {
  const key = createECDH('prime256v1').generateKeys().toString('base64url');
  // Login on the same device first as viewer, then as owner. The device moves
  // to the new account, which is the only one that can send to or remove it.
  group('createPushSubscriptions', 'POST', '/api/push/subscriptions', {
    body: { endpoint, keys: { p256dh: key, auth: randomBytes(16).toString('base64url') } },
    anonymous: 401, viewer: 200, invalid: { body: {}, status: 400 }, status: 200,
    viewerSave: { deviceId: '/id' }, expect: { '/id': '{{deviceId}}', '/ok': true, '/created': false },
  });
  group('createPushTest', 'POST', '/api/push/test', {
    anonymous: 401, viewer: 409, invalid: { invalidSession: true, status: 401 }, status: 200,
    expect: { '/ok': true, '/delivered': 1, '/expired': 0 },
  });
  const remove = { anonymous: 401, viewer: 200, status: 200, expect: { '/ok': true, '/removed': 1 } };
  group('deletePushSubscriptionsId', 'DELETE', '/api/push/subscriptions/{{deviceId}}', {
    ...remove, invalid: { path: '/api/push/subscriptions/unknown', status: 200 },
  });
  group('createPushUnsubscribe', 'POST', '/api/push/unsubscribe', {
    ...remove, role: 'guest', body: { endpoint: otherEndpoint }, invalid: { body: {}, status: 400 },
  });
}
