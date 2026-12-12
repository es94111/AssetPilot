import type { NextRequest } from 'next/server';
import { invoiceSyncResponse, invoiceToken } from '@/lib/invoiceRoutes';

export function POST(request: NextRequest) {
  return invoiceToken(request, 'invoices:sync', invoiceSyncResponse);
}
