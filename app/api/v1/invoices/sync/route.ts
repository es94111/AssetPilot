import type { NextRequest } from 'next/server';
import { invoiceSyncResponse, invoiceToken } from '@/lib/invoiceRoutes';
import { withTokenLedgerAudit } from '@/lib/ledgerScope';

function handlePOST(request: NextRequest) {
  return invoiceToken(request, 'invoices:sync', invoiceSyncResponse);
}

export const POST = withTokenLedgerAudit(handlePOST);
