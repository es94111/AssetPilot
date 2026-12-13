import type { NextRequest } from 'next/server';
import { jsonNoStore } from '@/lib/apiTokenRequestAuth';
import { invoiceToken, readInvoiceCandidates } from '@/lib/invoiceRoutes';

export function GET(request: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  return invoiceToken(request, ['invoices:read', 'transactions:read'], async (userId) => {
    const candidates = readInvoiceCandidates(userId, (await params).id, request);
    return jsonNoStore({ candidates: candidates.map(({ id, date, amount, note }) => ({ id, date, amount, note })) });
  });
}
