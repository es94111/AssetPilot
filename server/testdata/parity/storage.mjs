import dns from 'node:dns/promises';
import { syncBuiltinESMExports } from 'node:module';
import { randomBytes } from 'node:crypto';

const host = 's3.eu-central-1.s4.mega.io';
const bucket = 'parity-storage';
const version = { version: '1.2.3', buildNumber: 42, apkUrl: 'https://example.test/downloads/test.apk' };

export function storageEnv() {
  const env = { PARITY_STORAGE: '1' };
  for (const service of ['MEGA_S4', 'ASSETPILOT_RESTIC']) {
    env[service + '_ENDPOINT'] = 'https://' + host;
    env[service + '_REGION'] = 'eu-central-1';
    env[service + '_BUCKET'] = service === 'MEGA_S4' ? bucket : 'parity-queue';
    env[service + '_ACCESS_KEY_ID'] = randomBytes(12).toString('hex');
    env[service + '_SECRET_ACCESS_KEY'] = randomBytes(24).toString('hex');
  }
  env.ASSETPILOT_RESTIC_PASSWORD = randomBytes(24).toString('hex');
  return env;
}

// Keep the production S3 signing, validation and response handling. Neither
// the DNS lookup nor the object request may leave this child process.
export function installStorage(record, reject) {
  const lookup = dns.lookup;
  dns.lookup = async (name, options) => {
    if (name === '127.0.0.1') return lookup(name, options);
    if (name !== host || !options?.all) return reject();
    return [{ family: 4, address: '192.0.1.1' }];
  };
  syncBuiltinESMExports();
  return (url, init) => {
    const headers = new Headers(init?.headers);
    if (url.origin !== 'https://' + host || init?.redirect !== 'manual' ||
        !headers.get('authorization')?.startsWith('AWS4-HMAC-SHA256 ')) return reject();
    if (init.method === 'GET' && url.pathname === '/' + bucket + '/downloads/app-version.json') {
      record('manifest');
      return Response.json(version);
    }
    if (init.method === 'PUT' && url.pathname.startsWith('/' + bucket + '/test-archives/assetpilot-backup-') &&
        url.pathname.endsWith('.apb') && headers.get('content-type') === 'application/octet-stream' &&
        init.body?.length > 48 && Number(headers.get('content-length')) === init.body.length &&
        Buffer.from(init.body.subarray(0,4)).toString() === 'APB1') {
      record('archive');
      return new Response(null, { headers: { ETag: 'test-upload' } });
    }
    return reject();
  };
}

export function storage(group) {
  const read = { role: 'admin', status: 200, anonymous: 401, invalid: { invalidSession: true, status: 401 } };
  const write = { ...read, viewer: 403 };
  const bad = { status: 400, body: {} };
  const restic = '/api/database/restic';
  const mega = '/api/database/mega-s4';
  group('updateDatabaseRestic', 'PUT', restic, {
    ...write, body: { enabled: false, intervalHours: 4, retentionDays: 21, minimumSnapshots: 8 },
    invalid: { status: 400, body: { enabled: false, intervalHours: 4, retentionDays: 21, minimumSnapshots: 7 } },
    expect: { '/settings/enabled': false, '/settings/retentionDays': 21, '/configured': true },
  });
  group('createDatabaseRestic', 'POST', restic, {
    ...write, status: 202, save: { runId: '/id' }, expect: { '/status': 'queued' },
  });
  group('getDatabaseRestic', 'GET', restic, {
    ...read, expect: { '/lastRun/status': 'queued', '/lastRun/id': '{{runId}}', '/settings/minimumSnapshots': 8 },
  });
  const expect = { '/configured': true, '/prefix': 'test-archives', '/bucket': bucket };
  group('updateDatabaseMegaS4', 'PUT', mega, { ...write, body: { prefix: 'test-archives' }, invalid: bad, expect });
  group('getDatabaseMegaS4', 'GET', mega, { ...read, expect });
  group('getAppVersion', 'GET', '/api/app/version', {
    anonymous: 401, invalid: { status: 200, invalidSession: true }, status: 200,
    expect: { '/version': version.version, '/buildNumber': version.buildNumber },
  });
  const archive = { ...write, body: { passphrase: '{{backupPhrase}}' }, invalid: bad };
  group('getAccountDataBundle', 'GET', '/api/account/data-bundle', { ...read, role: 'owner', shared: true });
  group('createAccountDataBundle', 'POST', '/api/account/data-bundle', {
    role: 'owner', shared: true, anonymous: 401, viewer: 400, invalid: { status: 400 }, status: 200,
    replay: 'bundle', expect: { '/ok': true, '/perTable/accounts/skipped': 2, '/perTable/accounts/inserted': 0 },
  });
  group('createDatabaseMegaS4', 'POST', mega, {
    ...archive, save: { archiveName: '/filename' },
    expect: { '/ok': true, '/etag': 'test-upload', '/bucket': bucket },
  });
  group('createDatabaseExport', 'POST', '/api/database/export', { ...archive, issued: 'apb' });
  group('createDatabaseImport', 'POST', '/api/database/import', {
    ...write, invalid: bad, replay: 'apb', save: { snapshot: '/beforeRestorePath' }, expect: { '/ok': true },
  });
}
