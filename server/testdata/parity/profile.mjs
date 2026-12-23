// These endpoints operate on the caller's own preferences, not the data owner's.
export function profile(group) {
  const own = { status: 200, anonymous: 401, viewer: 200 };
  const invalidSession = { invalidSession: true, status: 401 };
  group('getSetupStatus', 'GET', '/api/setup/status', {
    status: 200, anonymous: 200, invalid: { path: '/api/setup/status?token=invalid', status: 200 },
    expect: { '/required': false, '/tokenActive': false },
  });
  // These GET routes do not require request bodies. A malformed session forces
  // the handler to reject an input that passed the proxy's cookie presence check.
  for (const [op, path] of [
    ['authMe', 'auth/me'], ['getUsersMe', 'users/me'], ['getAccountSessions', 'account/sessions'],
    ['listPasskeys', 'account/passkeys'], ['getPasskeys', 'passkeys'], ['getRecoveryCodeStatus', 'account/recovery-codes'],
    ['getAppNotificationCapture', 'app/notification-capture'],
    ['getUserApiTokens', 'user/api-tokens'], ['getUserDataAudit', 'user/data-audit?page=1'],
    ['getLoginLogs', 'user/login-audit?page=1'], ['getUserMcpCredentials', 'user/mcp-credentials'],
    ['listMcpOAuthConnections', 'user/mcp-oauth-connections'], ['getUserReportSchedules', 'user/report-schedules'],
    ['getUserSettingsDashboard', 'user/settings/dashboard'], ['getUserSettingsDefaultCurrency', 'user/settings/default-currency'],
    ['getUserSettingsPinnedCurrencies', 'user/settings/pinned-currencies'], ['getSmartAssistSettings', 'user/settings/smart-assist'],
    ['getUserWebhooks', 'user/webhooks'], ['getUserWebhooksDeliveries', 'user/webhooks/deliveries'],
    ['getPushPreferences', 'push/preferences'], ['getPushPublicKey', 'push/public-key'],
    ['getPushSubscriptions', 'push/subscriptions'],
  ]) {
    group(op, 'GET', '/api/' + path, { ...own, invalid: invalidSession });
  }
  for (const [op, path] of [
    ['updateAccountPassword', 'account/password'], ['updateAccountSettingsPassword', 'account/settings/password'],
  ]) {
    group(op, 'PUT', '/api/' + path, {
      status: 410, anonymous: 401, viewer: 410, body: {}, invalid: { body: [], status: 410 },
      expect: { '/code': 'password_auth_disabled' },
    });
  }
  group('deleteAccountSessionsId', 'DELETE', '/api/account/sessions/{{extraSession}}', {
    ...own, invalid: invalidSession, expect: { '/ok': true, '/current': false },
  });
  group('deleteAppNotificationCapture', 'DELETE', '/api/app/notification-capture', {
    ...own, invalid: invalidSession, expect: { '/success': true },
  });
  group('updateDisplayName', 'PUT', '/api/account/display-name', {
    ...own, body: { displayName: '  測試姓名  ' }, invalid: { body: { displayName: '' }, status: 400 },
    expect: { '/displayName': '測試姓名' },
  });
  group('updateAccountSettingsDisplayName', 'PUT', '/api/account/settings/display-name', {
    ...own, body: { displayName: '帳本使用者' }, invalid: { body: { displayName: 'a'.repeat(65) }, status: 400 },
  });
  group('updateTheme', 'PUT', '/api/account/theme', {
    ...own, body: { themeMode: 'DARK' }, invalid: { body: { themeMode: 'unknown' }, status: 200 },
    expect: { '/themeMode': 'dark' },
  });
  group('updateAccountSettingsTheme', 'PUT', '/api/account/settings/theme', {
    ...own, body: { themeMode: 'light' }, invalid: { body: { themeMode: 'unknown' }, status: 400 },
    expect: { '/themeMode': 'light' },
  });
  group('createAccountSettingsLanguage', 'POST', '/api/account/settings/language', {
    ...own, body: { locale: 'en' }, invalid: { body: { locale: 0 }, status: 400 }, expect: { '/ok': true },
  });
  group('patchUsersMeTimezone', 'PATCH', '/api/users/me/timezone', {
    ...own, body: { timezone: 'Asia/Tokyo', source: 'manual' }, ignore: ['/updated_at'],
    invalid: { body: { timezone: 'Invalid/Zone' }, status: 400 }, expect: { '/timezone': 'Asia/Tokyo' },
  });
  group('updateUserSettingsDashboard', 'PUT', '/api/user/settings/dashboard', {
    ...own, body: { layout: {}, expectedUpdatedAt: 0 }, ignore: ['/updatedAt'],
    invalid: { body: { layout: {} }, status: 400 },
  });
  group('updateUserSettingsPinnedCurrencies', 'PUT', '/api/user/settings/pinned-currencies', {
    ...own, body: { pinnedCurrencies: ['TWD', 'JPY'] }, ignore: ['/updatedAt'],
    invalid: { body: { pinnedCurrencies: [] }, status: 400 }, expect: { '/pinnedCurrencies/1': 'JPY' },
  });
  group('updateUserSettingsDefaultCurrency', 'PUT', '/api/user/settings/default-currency', {
    ...own, body: { defaultCurrency: 'TWD' }, ignore: ['/updatedAt'],
    invalid: { body: { defaultCurrency: '??' }, status: 400 }, expect: { '/defaultCurrency': 'TWD' },
  });
  group('updateSmartAssistSettings', 'PUT', '/api/user/settings/smart-assist', {
    ...own, body: { enabled: true }, invalid: { body: { enabled: 'true' }, status: 400 }, expect: { '/enabled': true },
  });
  group('updatePushPreferences', 'PUT', '/api/push/preferences', {
    ...own, body: { preferences: { bill_due: false } }, invalid: { body: { bill_due: 1 }, status: 400 },
    expect: { '/preferences/bill_due': false },
  });

  // Disabled schedules exercise permissions and serialization without dispatching reports.
  const schedules = '/api/user/report-schedules';
  const timestamps = ['/createdAt', '/updatedAt'];
  group('createUserReportSchedules', 'POST', schedules, {
    status: 201, anonymous: 401, viewer: 403, save: { schedule: '/id' }, ignore: timestamps,
    body: { freq: 'monthly', dayOfMonth: 0, enabled: false, ledgerId: '{{ledger}}' },
    invalid: { body: { freq: 'bad' }, status: 400 }, expect: { '/enabled': false, '/dayOfMonth': 0 },
  });
  group('updateUserReportSchedulesId', 'PUT', schedules + '/{{schedule}}', {
    ...own, viewer: 404, body: { hour: 14 }, invalid: { body: {}, status: 400 },
    ignore: timestamps, expect: { '/hour': 14, '/enabled': false },
  });
  group('deleteUserReportSchedulesId', 'DELETE', schedules + '/{{schedule}}', {
    status: 204, anonymous: 401, viewer: 404, invalid: { path: schedules + '/missing', status: 404 },
  });
}
