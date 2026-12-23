import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test, { after } from 'node:test';
import { nodeRunsJob } from '../../lib/goJobs.ts';

// Loading the scheduler modules initializes test secrets. Keep them out of the checkout.
const testDirectory = mkdtempSync(join(tmpdir(), 'assetpilot-go-jobs-'));
const priorEnvPath = process.env.ENV_PATH;
process.env.ENV_PATH = join(testDirectory, '.env');
after(() => {
  if (priorEnvPath === undefined) delete process.env.ENV_PATH;
  else process.env.ENV_PATH = priorEnvPath;
  rmSync(testDirectory, { recursive: true, force: true });
});

const jobs = [
  'recurring', 'invoice-match', 'stock-recurring', 'stock-price', 'webhook',
  'push', 'audit-prune', 'reports', 'restic', 'keyring',
] as const;

test('Node retains all background jobs by default and ignores unrecognized names', () => {
  const previous = process.env.ASSETPILOT_GO_JOBS;
  try {
    delete process.env.ASSETPILOT_GO_JOBS;
    for (const job of jobs) assert.equal(nodeRunsJob(job), true, job);
    for (const value of ['', ' , ', 'all', 'unknown', 'stock', 'PUSH']) {
      process.env.ASSETPILOT_GO_JOBS = value;
      for (const job of jobs) assert.equal(nodeRunsJob(job), true, job);
    }
  } finally {
    restore(previous);
  }
});

test('each job can be handed off independently and restored', () => {
  const previous = process.env.ASSETPILOT_GO_JOBS;
  try {
    for (const selected of jobs) {
      process.env.ASSETPILOT_GO_JOBS = '  ' + selected + ',,' + selected;
      for (const job of jobs) assert.equal(nodeRunsJob(job), job !== selected, job);
    }
    process.env.ASSETPILOT_GO_JOBS = jobs.join(', ');
    for (const job of jobs) assert.equal(nodeRunsJob(job), false, job);
    delete process.env.ASSETPILOT_GO_JOBS;
    for (const job of jobs) assert.equal(nodeRunsJob(job), true, job);
  } finally {
    restore(previous);
  }
});

function restore(previous: string | undefined) {
  if (previous === undefined) delete process.env.ASSETPILOT_GO_JOBS;
  else process.env.ASSETPILOT_GO_JOBS = previous;
}

test('delegated startup jobs do not start scans, heartbeats or timers', async (t) => {
  const { startInvoiceMatchScheduler } = await import('../../lib/invoiceMatchScheduler');
  const { startKeyringRotationScheduler } = await import('../../lib/keyringRotationScheduler');
  const { startWebPushScheduler } = await import('../../lib/webPushEvents');
  const previous = process.env.ASSETPILOT_GO_JOBS;
  try {
    process.env.ASSETPILOT_GO_JOBS = 'invoice-match, keyring, push';
    const timer = t.mock.method(globalThis, 'setInterval', () => {
      throw new Error('unexpected background timer');
    });
    startInvoiceMatchScheduler();
    startKeyringRotationScheduler();
    startWebPushScheduler();
    assert.equal(timer.mock.callCount(), 0);
    delete process.env.ASSETPILOT_GO_JOBS;
    assert.throws(startInvoiceMatchScheduler, /unexpected background timer/);
    assert.equal(timer.mock.callCount(), 1);
  } finally {
    restore(previous);
  }
});

test('delegated recurring checks skip the database for personal and shared ledgers', async () => {
  const { processDueRecurringOncePerDay } = await import('../../lib/apiHelpers');
  const { processDueRecurringForLedger } = await import('../../lib/ledgerContext');
  const previous = process.env.ASSETPILOT_GO_JOBS;
  try {
    process.env.ASSETPILOT_GO_JOBS = 'recurring';
    // This process deliberately has no initialized database.
    processDueRecurringOncePerDay('owner', 'Asia/Taipei');
    processDueRecurringForLedger('owner', 'Asia/Taipei', {
      ledgerId: 'shared', actorUserId: 'editor', actorEmail: 'editor@example.test', role: 'editor',
    });
  } finally {
    restore(previous);
  }
});
