import { rootCertificates } from 'node:tls';
import { X509Certificate } from 'node:crypto';

// All mutations use the disposable admin database and temporary per-station paths.
export function admin(group) {
  const read = { role: 'admin', status: 200, anonymous: 401, invalid: { invalidSession: true, status: 401 } };
  const write = { ...read, viewer: 403 };
  const bad = (body) => ({ body, status: 400 });
  group('getAdminDataAudit', 'GET', '/api/admin/data-audit?page=1', {
    ...read, invalid: { path: '/api/admin/data-audit?page=-1', status: 200 }, expect: { '/page': 1 },
  });
  for (const [operation, path] of [
    ['getAdminUsers', 'users'], ['getAdminLoginAudit', 'login-audit?scope=all'],
    ['getAdminNotificationAi', 'notification-ai'], ['getAdminSystemSettings', 'system-settings'],
    ['getAdminKeyringRotation', 'keyring-rotation'],
  ]) group(operation, 'GET', '/api/admin/' + path, read);
  group('getAdminEmailProviders', 'GET', '/api/admin/email-providers', {
    ...read, expect: { '/primary': 'smtp', '/configured/smtp': true },
  });
  group('createAdminUsers', 'POST', '/api/admin/users', {
    ...write, body: { email: 'disabled@example.test' }, invalid: { body: [], status: 410 },
    status: 410, expect: { '/code': 'password_auth_disabled' },
  });
  group('updateAdminUsersIdPassword', 'PUT', '/api/admin/users/guest/password', {
    ...write, body: {}, invalid: { body: [], status: 410 }, status: 410, viewer: 410, anonymous: 401,
    expect: { '/code': 'password_auth_disabled' },
  });
  const retention = '/api/admin/data-audit/retention';
  group('updateAdminDataAuditRetention', 'PUT', retention, {
    ...write, body: { retention_days: '180' }, invalid: bad({ retention_days: '3' }), expect: { '/ok': true },
  });
  group('getAdminDataAuditRetention', 'GET', retention, { ...read, expect: { '/retention_days': '180' } });
  group('getAdminDataAuditExport', 'GET', '/api/admin/data-audit/export?action=test.old', {
    ...read, sheet: 'csv', expect: { '/rows/0/3': 'action', '/rows/1/0': 'old-log', '/rows/1/3': 'test.old' },
  });
  const purge = { confirm: 'PURGE_EXPIRED_AUDIT_LOGS' };
  group('createAdminDataAuditPurge', 'POST', '/api/admin/data-audit/purge', {
    ...write, body: purge, invalid: bad({}), expect: { '/deleted': 1, '/retention_days': '180' }, timestamps: ['/cutoff'],
  });
  group('deleteAdminLoginAuditLogid', 'DELETE', '/api/admin/login-audit/single', {
    ...write, invalid: { path: '/api/admin/login-audit/absent', status: 404 }, expect: { '/deleted': 1 },
  });
  const ids = ['one', 'one', 'two'];
  group('createAdminLoginAuditBatchDelete', 'POST', '/api/admin/login-audit/batch-delete', {
    ...write, body: { ids, confirm: 'DELETE_LOGIN_AUDIT_LOGS' }, invalid: bad({ ids }), expect: { '/deleted': 2 },
  });
  group('updateAdminSystemSettings', 'PUT', '/api/admin/system-settings', {
    ...write, body: { stockAutoUpdateEnabled: false }, invalid: bad({ stockAutoUpdateEnabled: 'bad' }),
    expect: { '/success': true, '/stockAutoUpdateEnabled': false },
  });
  group('createAdminTestEmail', 'POST', '/api/admin/test-email', {
    ...write, body: {}, expect: { '/success': true, '/to': 'admin@example.test' },
  });
  group('createAdminStockPriceUpdateRunNow', 'POST', '/api/admin/stock-price-update/run-now', {
    ...write, body: {}, expect: { '/status': 'completed', '/updatedRows': 0, '/failed': 0 },
  });
  for (const [operation, action] of [
    ['createAdminTransactionPhotosCompress', 'compress'], ['createAdminTransactionPhotosEncrypt', 'encrypt'],
  ]) group(operation, 'POST', '/api/admin/transaction-photos/' + action, {
    ...write, body: {}, expect: { '/scanned': 0, '/failed': 0 },
  });
  const config = { endpoint: 'https://ai.example.test/v1/chat/completions', model: 'test', version: 0, enabled: false };
  group('updateAdminNotificationAi', 'PUT', '/api/admin/notification-ai', {
    ...write, body: config, invalid: { body: { ...config, version: 35 }, status: 409 },
    expect: { '/enabled': false, '/version': 1, '/hasApiKey': false },
  });
  group('updateAdminUsersId', 'PUT', '/api/admin/users/discard', {
    ...write, body: { isAdmin: false }, invalid: bad({ isAdmin: 'false' }),
    expect: { '/isAdmin': false, '/id': 'discard' },
  });
  group('deleteAdminUsersId', 'DELETE', '/api/admin/users/discard', {
    ...write, invalid: { path: '/api/admin/users/absent', status: 404 }, expect: { '/ok': true },
  });
  const certs = '/api/admin/certs';
  // Only the public PEM shipped with Node. No private key is needed.
  const cert = rootCertificates[0];
  const fingerprint = new X509Certificate(cert).fingerprint256;
  for (const [op, suffix] of [['createAdminCertsOrigin', '/origin'], ['createAdminCertsOriginCa', '/origin/ca']]) {
    group(op, 'POST', certs + suffix, {
      ...write, body: { cert }, invalid: bad({ cert: 'not-pem' }),
      expect: { '/ok': true, '/cert/fingerprint256': fingerprint, '/requiresRestart': true },
    });
  }
  group('getAdminCerts', 'GET', certs, {
    ...read, expect: { '/originKeyExists': false, '/originCert/fingerprint256': fingerprint, '/originCa/fingerprint256': fingerprint },
  });
  group('deleteAdminCertsOrigin', 'DELETE', certs + '/origin?target=cert', {
    ...write, invalid: { path: certs + '/origin?target=invalid', status: 400 }, expect: { '/target': 'cert' },
  });
  group('deleteAdminCertsOriginCa', 'DELETE', certs + '/origin/ca', { ...write, expect: { '/ok': true } });

  const rotation = '/api/admin/keyring-rotation';
  const schedules = ['api-token', 'jwt', 'photo'].map((purpose) => ({ purpose, enabled: false, intervalDays: 90 }));
  group('updateAdminKeyringRotation', 'PUT', rotation, {
    ...write, body: { expectedInstanceCount: 1, backupConfirmed: false, schedules },
    invalid: bad({ expectedInstanceCount: 0 }), expect: { '/success': true, '/status/schedules/0/enabled': false },
  });
  group('createAdminKeyringRotation', 'POST', rotation, {
    ...write, body: { purpose: 'jwt', action: 'pause' }, invalid: bad({ purpose: 'jwt', action: 'bad' }),
    expect: { '/status/schedules/1/purpose': 'jwt', '/status/schedules/1/paused': true },
  });
  const time = '/api/admin/server-time';
  group('updateAdminServerTime', 'PUT', time, {
    ...write, body: { mode: 'offset', offsetMs: 500 }, invalid: bad({ mode: 'offset', offsetMs: 'bad' }),
    expect: { '/offsetMs': 500, '/success': true },
  });
  group('getAdminServerTime', 'GET', time, { ...read, expect: { '/offsetMs': 500, '/uptimeSeconds': 60 } });
  group('createAdminServerTimeNtpSync', 'POST', time + '/ntp-sync', {
    ...write, body: { host: 'clock.example.test', dryRun: false },
    expect: { '/success': true, '/stratum': 2, '/offsetMs': 2000, '/host': 'clock.example.test' },
  });
  const legacy = '/api/admin/report-schedule';
  group('createAdminReportScheduleRunNow', 'POST', legacy + '/run-now', {
    ...write, body: {}, status: 501, invalid: { body: { hour: -1 }, status: 501 },
  });
  group('updateAdminReportSchedule', 'PUT', legacy, {
    ...write, body: { freq: 'off', hour: 8 }, invalid: bad({ hour: 28 }), expect: { '/success': true, '/freq': 'off' },
  });
  group('getAdminReportSchedule', 'GET', legacy, {
    ...read, expect: { '/deprecated': true, '/hour': 8, '/freq': 'off' },
  });
  const base = '/api/admin/report-schedules';
  const detail = base + '/{{schedule}}';
  const timestamps = ['/createdAt', '/updatedAt'];
  const body = { userId: 'guest', freq: 'weekly', weekday: 2, hour: 13, enabled: false };
  group('createAdminReportSchedules', 'POST', base, {
    ...write, body, invalid: bad({ ...body, freq: 'invalid' }), status: 201, timestamps,
    save: { schedule: '/id' }, expect: { '/enabled': false, '/weekday': 2 },
  });
  group('updateAdminReportSchedulesId', 'PUT', detail, {
    ...write, body: { hour: 10 }, invalid: bad({}), timestamps, expect: { '/hour': 10, '/enabled': false },
  });
  group('getAdminReportSchedules', 'GET', base + '?userId=guest', {
    ...read, timestamps: ['/0/createdAt', '/0/updatedAt'],
    expect: { '/0/id': '{{schedule}}', '/0/hour': 10, '/0/enabled': false },
  });
  group('createAdminReportSchedulesIdRunNow', 'POST', detail + '/run-now', {
    ...write, body: {}, invalid: { path: base + '/missing/run-now', status: 404 }, expect: { '/status': 'disabled', '/sent': 0 },
  });
  group('deleteAdminReportSchedulesId', 'DELETE', detail, {
    ...write, status: 204, invalid: { path: base + '/missing', status: 404 },
  });
}
