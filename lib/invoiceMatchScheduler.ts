import { nodeRunsJob } from './goJobs';
import { DatabaseUnavailableError } from './db';
import { retryPendingInvoiceMatches } from './invoiceStore';

let timer: ReturnType<typeof setInterval> | undefined;

export function startInvoiceMatchScheduler(): void {
  if (!nodeRunsJob('invoice-match')) return;
  if (timer) return;
  const tick = () => {
    try {
      retryPendingInvoiceMatches();
    } catch (error) {
      if (!(error instanceof DatabaseUnavailableError)) console.warn('[invoices] automatic matching retry failed');
    }
  };
  timer = setInterval(tick, 10_000);
  timer.unref();
}
