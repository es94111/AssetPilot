import type { NextRequest } from 'next/server';
import { invoiceSession, invoiceSyncResponse } from '@/lib/invoiceRoutes';

export function POST(request: NextRequest) {
  return invoiceSession(request, invoiceSyncResponse);
}
