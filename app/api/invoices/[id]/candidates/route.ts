import type { NextRequest } from 'next/server';
import { invoiceCandidatesResponse, invoiceSession } from '@/lib/invoiceRoutes';

export function GET(request: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  return invoiceSession(request, async (userId) => invoiceCandidatesResponse(userId, (await params).id, request));
}
