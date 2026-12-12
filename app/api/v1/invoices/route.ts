import type { NextRequest } from 'next/server';
import { invoiceListResponse, invoiceToken } from '@/lib/invoiceRoutes';

export function GET(request: NextRequest) {
  return invoiceToken(request, 'invoices:read', (userId) => invoiceListResponse(userId, request));
}
