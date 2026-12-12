import type { NextRequest } from 'next/server';
import { invoiceDetailResponse, invoiceToken } from '@/lib/invoiceRoutes';

export function GET(request: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  return invoiceToken(request, 'invoices:read', async (userId) => invoiceDetailResponse(userId, (await params).id));
}
