import type { NextRequest } from 'next/server';
import { invoiceListResponse, invoiceSession } from '@/lib/invoiceRoutes';

export function GET(request: NextRequest) {
  return invoiceSession(request, (userId) => invoiceListResponse(userId, request));
}
