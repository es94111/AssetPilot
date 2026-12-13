import type { NextRequest } from 'next/server';
import { changeInvoiceResponse, invoiceDetailResponse, invoiceSession } from '@/lib/invoiceRoutes';

type Context = { params: Promise<{ id: string }> };

export function GET(request: NextRequest, { params }: Context) {
  return invoiceSession(request, async (userId) => invoiceDetailResponse(userId, (await params).id));
}

export function PATCH(request: NextRequest, { params }: Context) {
  return invoiceSession(request, async (userId, body) => changeInvoiceResponse(userId, (await params).id, body));
}
