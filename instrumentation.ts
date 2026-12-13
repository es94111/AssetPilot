// instrumentation.ts — initialize the database runtime at server startup.
// Request-triggered maintenance is handled in lib/requestMaintenance.ts. Web Push also has
// a low-frequency unref'ed sweep so subscribed users receive day-based events while inactive;
// the timer does not keep an otherwise idle Node process alive. Database reconnects use an
// unref'ed backoff in lib/db.ts.
// Next.js owns shutdown and waits for active HTTP requests before exiting.

import * as Sentry from '@sentry/nextjs';

// Server Component／Route Handler／Server Action 未處理錯誤上報 Sentry
//（未設定 DSN 時 SDK 停用，為 no-op）。
export const onRequestError = Sentry.captureRequestError;

export async function register() {
  // Sentry 依 runtime 載入對應設定；未設定 DSN 時 init 為停用狀態。
  if (process.env.NEXT_RUNTIME === 'nodejs') {
    await import('./sentry.server.config');
  } else if (process.env.NEXT_RUNTIME === 'edge') {
    await import('./sentry.edge.config');
  }

  if (process.env.NEXT_RUNTIME !== 'nodejs') return;

  let databaseReady = false;
  try {
    const db = await import('./lib/db');
    await db.initDB();
    databaseReady = true;

    const { resolveRootKek } = await import('./lib/rootKekProvider');
    await resolveRootKek();

    const { initializeKeyring } = await import('./lib/keyring');
    initializeKeyring();

    try {
      const { ensureSetupBootstrapToken } = await import('./lib/setupBootstrap');
      const boot = ensureSetupBootstrapToken();
      if (boot) {
        const expires = new Date(boot.expiresAt).toISOString();
        const lines = boot.token
          ? ['[setup] 尚未初始化：請開啟 /setup 並輸入下列一次性初始化憑證（僅顯示一次，請妥善保存）', '[setup] token: ' + boot.token, '[setup] 到期時間: ' + expires]
          : ['[setup] 尚未初始化：請開啟 /setup 並輸入環境變數 SETUP_BOOTSTRAP_TOKEN 設定的憑證', '[setup] 到期時間: ' + expires];
        console.warn(lines.join('\n'));
      }
    } catch (error) {
      console.error('[setup] bootstrap token initialisation failed', error instanceof Error ? error.message : 'unknown');
    }
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    if (databaseReady) {
      console.error(`[keyring] startup validation failed: ${message}`);
      throw error;
    }
    // Database availability is a runtime dependency, not a reason to make
    // Next.js fail its instrumentation hook. lib/db.ts keeps retrying with an
    // unref'ed backoff and publishes the adapter once migrations succeed.
    console.error(`[db] startup connection unavailable; retrying: ${message}`);
  }

  if (process.env.NEXT_RUNTIME === 'nodejs') {
    void import('./lib/keyringRotationScheduler')
      .then(({ startKeyringRotationScheduler }) => startKeyringRotationScheduler())
      .catch((error) => console.error('[keyring] rotation scheduler startup failed', error));
    void import('./lib/webPushEvents')
      .then(({ startWebPushScheduler }) => startWebPushScheduler())
      .catch((error) => console.error('[web-push] scheduler startup failed', error));
    void import('./lib/resticBackupScheduler')
      .then(({ startResticBackupScheduler }) => startResticBackupScheduler())
      .catch(() => console.error('[restic-backup] scheduler startup failed'));
    void import('./lib/invoiceMatchScheduler')
      .then(({ startInvoiceMatchScheduler }) => startInvoiceMatchScheduler())
      .catch(() => console.error('[invoices] matching scheduler startup failed'));
  }
}
