import type { NextRequest } from 'next/server';
import { jsonNoStore } from '@/lib/apiTokenRequestAuth';
import { invoiceSession, readInvoiceCandidates } from '@/lib/invoiceRoutes';

export function GET(request: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  return invoiceSession(request, async (userId) =>
    jsonNoStore({ candidates: readInvoiceCandidates(userId, (await params).id, request) }));
}
