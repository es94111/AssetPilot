import { NextResponse, type NextRequest } from 'next/server';
import { requireAuth } from './apiHelpers';
import { isWriteScope } from './apiRateLimit';
import type { ApiTokenScope } from './apiTokenCore';
import {
  jsonNoStore,
  ledgerScopeError,
  readJsonBody,
  readRequestedLedgerId,
  requireApiToken,
} from './apiTokenRequestAuth';
import { resolveLedgerScope } from './ledgerScope';
import {
  canUsePersonalInvoices,
  InvoiceError,
  isInvoiceAllocationMethod,
  isInvoicePeriod,
  isTwdAmount,
} from './invoiceCore';
import {
  getInvoiceCandidates,
  getInvoiceDetail,
  listInvoices,
  setInvoiceBinding,
  updateInvoiceAllocation,
  updateInvoiceItemCategories,
} from './invoiceStore';
import { disconnectInvoiceProvider, getInvoiceSettings, saveInvoiceSettings, syncInvoices } from './invoiceSync';
import { isValidIsoDate } from './userTime';

type InvoiceAction = (userId: string, body: Record<string, unknown>) => NextResponse | Promise<NextResponse>;
type InvoiceTokenScope = Extract<ApiTokenScope, `invoices:${string}`>;

async function respond(action: () => NextResponse | Promise<NextResponse>) {
  try {
    return await action();
  } catch (error) {
    if (error instanceof InvoiceError) return jsonNoStore({ error: error.message, code: error.code }, { status: error.status });
    throw error;
  }
}

function personalLedgerRequired() {
  return jsonNoStore({ error: '請切換到個人帳本使用發票功能', code: 'PersonalLedgerRequired' }, { status: 403 });
}

export async function invoiceSession(request: NextRequest, action: InvoiceAction) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;
  if (!canUsePersonalInvoices(auth.userId, auth.actorUserId, auth.isSharedLedger)) return personalLedgerRequired();

  const method = request.method;
  const hasJsonBody = method === 'POST' || method === 'PUT' || method === 'PATCH';
  const parsed = hasJsonBody ? await readJsonBody(request) : null;
  if (parsed && !parsed.ok) return parsed.response;
  return respond(() => action(auth.userId, parsed?.body ?? {}));
}

export async function invoiceToken(
  request: NextRequest,
  requiredScope: InvoiceTokenScope | readonly [InvoiceTokenScope, 'transactions:read'],
  action: InvoiceAction,
) {
  const auth = requireApiToken(request, requiredScope);
  if (auth instanceof NextResponse) return auth;
  const write = isWriteScope(typeof requiredScope === 'string' ? requiredScope : requiredScope[0]);
  const parsed = write ? await readJsonBody(request) : null;
  if (parsed && !parsed.ok) return parsed.response;
  const body = parsed?.body ?? {};
  if (body.ledgerId !== undefined && typeof body.ledgerId !== 'string') {
    return jsonNoStore({ error: 'ledgerId 必須為字串', code: 'ValidationError' }, { status: 400 });
  }
  const scope = resolveLedgerScope({
    userId: auth.userId,
    ledgerId: readRequestedLedgerId(request, body),
    write,
  });
  if (!scope.ok) return ledgerScopeError(scope.reason);
  if (!canUsePersonalInvoices(scope.dataOwnerId, auth.userId, scope.isShared)) return personalLedgerRequired();
  return respond(() => action(auth.userId, body));
}

export function invoiceListResponse(userId: string, request: NextRequest) {
  const params = request.nextUrl.searchParams;
  const status = params.get('bindingStatus');
  if (status !== null && status !== 'linked' && status !== 'unlinked') throw new InvoiceError('綁定狀態無效');
  const page = Number(params.get('page') ?? 1);
  const limit = Number(params.get('limit') ?? 30);
  if (!Number.isSafeInteger(page) || page < 1 || page > 100000
    || !Number.isSafeInteger(limit) || limit < 1 || limit > 100) {
    throw new InvoiceError('頁碼或每頁筆數無效');
  }
  return jsonNoStore(listInvoices(userId, status, page, limit));
}

export function invoiceDetailResponse(userId: string, invoiceId: string) {
  return jsonNoStore(getInvoiceDetail(userId, invoiceId));
}

export function readInvoiceCandidates(userId: string, invoiceId: string, request: NextRequest) {
  const date = request.nextUrl.searchParams.get('date');
  if (date !== null && !isValidIsoDate(date)) throw new InvoiceError('日期格式無效');
  return getInvoiceCandidates(userId, invoiceId, date ?? undefined);
}

export function changeInvoiceResponse(userId: string, invoiceId: string, body: Record<string, unknown>) {
  // One edit kind per request: a mixed body must never silently drop the
  // fields the chosen branch does not apply.
  const binding = Object.hasOwn(body, 'transactionId');
  const itemCategories = Object.hasOwn(body, 'itemCategories');
  const allocation = ['allocationMethod', 'voucherAmount', 'fullyVoucherCovered', 'items']
    .some((key) => Object.hasOwn(body, key));
  if ([binding, itemCategories, allocation].filter(Boolean).length > 1) {
    throw new InvoiceError('請分開更新發票綁定、品項分類與分攤設定');
  }

  if (itemCategories) {
    const edits = body.itemCategories;
    if (!Array.isArray(edits) || edits.length === 0 || edits.length > 1000
      || edits.some((edit) => !edit || typeof edit !== 'object' || Array.isArray(edit)
        || Object.keys(edit).some((key) => key !== 'id' && key !== 'categoryId')
        || typeof edit.id !== 'string' || !edit.id || edit.id.length > 128
        || !Object.hasOwn(edit, 'categoryId')
        || (edit.categoryId !== null
          && (typeof edit.categoryId !== 'string' || !edit.categoryId || edit.categoryId.length > 128)))
      || new Set(edits.map((edit) => edit.id)).size !== edits.length) {
      throw new InvoiceError('請確認品項分類');
    }
    return jsonNoStore(updateInvoiceItemCategories(userId, invoiceId, edits));
  }

  if (binding) {
    if (body.transactionId !== null && (typeof body.transactionId !== 'string' || !body.transactionId || body.transactionId.length > 128)) {
      throw new InvoiceError('交易編號無效');
    }
    return jsonNoStore(setInvoiceBinding(userId, invoiceId, body.transactionId));
  }

  const { allocationMethod, voucherAmount, fullyVoucherCovered, items } = body;
  if (!isInvoiceAllocationMethod(allocationMethod) || !Array.isArray(items)
    || (voucherAmount !== null && !isTwdAmount(voucherAmount))
    || (fullyVoucherCovered !== undefined && typeof fullyVoucherCovered !== 'boolean')) {
    throw new InvoiceError('分攤方式、品項或禮券金額無效');
  }
  if (items.some((item) => !item || typeof item.id !== 'string'
    || (item.categoryId !== null && (typeof item.categoryId !== 'string' || !item.categoryId || item.categoryId.length > 128))
    || (item.manualAmount !== null && !isTwdAmount(item.manualAmount)))) {
    throw new InvoiceError('請確認品項分類與分攤金額');
  }
  return jsonNoStore(updateInvoiceAllocation(userId, invoiceId, { allocationMethod, voucherAmount, fullyVoucherCovered, items }));
}

export function invoiceSettingsResponse(userId: string) {
  return jsonNoStore(getInvoiceSettings(userId));
}

export async function saveInvoiceSettingsResponse(userId: string, body: Record<string, unknown>) {
  const { allocationMethod, token } = body;
  if (!isInvoiceAllocationMethod(allocationMethod) || (token !== undefined && typeof token !== 'string')) {
    throw new InvoiceError('分攤方式或連線金鑰無效');
  }
  return jsonNoStore(await saveInvoiceSettings(userId, allocationMethod, token?.trim()));
}

export function disconnectInvoiceResponse(userId: string) {
  return jsonNoStore(disconnectInvoiceProvider(userId));
}

export async function invoiceSyncResponse(userId: string, body: Record<string, unknown>) {
  const { period } = body;
  if (period !== undefined && !isInvoicePeriod(period)) throw new InvoiceError('請輸入有效的民國發票期別');
  return jsonNoStore(await syncInvoices(userId, period));
}
