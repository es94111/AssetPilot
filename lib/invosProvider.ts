import Decimal from 'decimal.js';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StreamableHTTPClientTransport, StreamableHTTPError } from '@modelcontextprotocol/sdk/client/streamableHttp.js';
import { InvoiceError, isInvoicePeriod, isTwdAmount } from './invoiceCore';
import { isValidIsoDate, partsInTz } from './userTime';

const INVOS_ENDPOINT = 'https://mdata-mcp.invos.com.tw/invoice/mcp';
const INVOS_DATE_TIME = /^\d{4}([-/])\d{2}\1\d{2}(?:[T ](?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d(?:\.\d+)?)?(?:Z| ?[+-]\d{2}:?\d{2})?)?$/i;
const MAX_ISSUED_AT_LENGTH = 60;
const MAX_INVOICES = 10_000;
const MAX_PAGES = 500;
const MAX_ITEMS_PER_INVOICE = 1_000;
const TOOL_TIMEOUT_MS = 15_000;
const SYNC_TIMEOUT_MS = 90_000;

export interface InvosInvoiceItem {
  name: string;
  quantity: string | null;
  unitPrice: string | null;
  subtotal: string;
  adjustedSubtotal: string;
}

export interface InvosInvoice {
  invoiceNumber: string;
  issueDate: string;
  issuedAt: string;
  sellerName: string;
  sellerId: string;
  invoiceTotal: number;
  detailsDiscountTotal: string;
  items: InvosInvoiceItem[];
}

function object(value: unknown): Record<string, unknown> {
  return value !== null && typeof value === 'object' && !Array.isArray(value)
    ? value as Record<string, unknown>
    : {};
}

function text(value: unknown, maxLength = 200): string {
  return typeof value === 'string' || typeof value === 'number'
    ? String(value).trim().slice(0, maxLength)
    : '';
}

function money(value: unknown): Decimal | null {
  if (typeof value !== 'number' && typeof value !== 'string') return null;
  const raw = String(value).trim();
  if (!/^-?\d{1,16}(\.\d{1,8})?$/.test(raw)) return null;
  const amount = new Decimal(raw);
  return amount.abs().lte(Number.MAX_SAFE_INTEGER) ? amount : null;
}

function taipeiDate(value: string): string | null {
  const date = value.slice(0, 10).replaceAll('/', '-');
  if (!isValidIsoDate(date)) return null;
  if (!/(?:[zZ]|[+-]\d{2}:?\d{2})$/.test(value)) return date;
  const ms = Date.parse(value);
  if (Number.isNaN(ms)) return null;
  const dateParts = partsInTz('Asia/Taipei', ms);
  return [dateParts.year, dateParts.month, dateParts.day]
    .map((part, index) => String(part).padStart(index === 0 ? 4 : 2, '0')).join('-');
}

function providerFormatError(): InvoiceError {
  return new InvoiceError('發票存摺回傳的資料格式無法辨識，請稍後重試', 502, 'InvoiceProviderFormat');
}

function normalizeItems(raw: unknown): Pick<InvosInvoice, 'items' | 'detailsDiscountTotal'> {
  if (raw == null) return { items: [], detailsDiscountTotal: '0' };
  if (!Array.isArray(raw) || raw.length > MAX_ITEMS_PER_INVOICE) throw providerFormatError();
  const rows = raw.map((input) => {
    const row = object(input);
    const quantity = money(row.quantity ?? row.qty);
    const unitPrice = money(row.unit_price ?? row.unitPrice ?? row.price);
    const subtotal = money(row.total_price) ?? money(row.subtotal ?? row.amount ?? row.total)
      ?? (quantity && unitPrice ? quantity.mul(unitPrice) : null);
    return {
      id: text(row.id ?? row.item_id ?? row.sequence, 100),
      appliesTo: text(row.applies_to_item_id ?? row.discount_for_item_id, 100),
      name: text(row.name ?? row.item_name ?? row.description),
      quantity: quantity?.toString() ?? null,
      unitPrice: unitPrice?.toString() ?? null,
      subtotal,
    };
  });

  const itemDiscounts = new Map<string, Decimal>();
  let detailsDiscountTotal = new Decimal(0);
  for (const line of rows) {
    if (!line.subtotal?.lt(0)) continue;
    detailsDiscountTotal = detailsDiscountTotal.minus(line.subtotal);
    if (!line.appliesTo) continue;
    const discount = itemDiscounts.get(line.appliesTo) ?? new Decimal(0);
    itemDiscounts.set(line.appliesTo, discount.plus(line.subtotal.abs()));
  }
  const items = rows.flatMap((line) => {
    if (!line.name || line.subtotal?.lt(0)) return [];
    // A named line with a missing subtotal can still be allocated manually.
    if (!line.subtotal) {
      return [{ name: line.name, quantity: line.quantity, unitPrice: line.unitPrice, subtotal: '', adjustedSubtotal: '' }];
    }
    const adjusted = Decimal.max(0, line.subtotal.minus(itemDiscounts.get(line.id) ?? 0));
    return [{
      name: line.name,
      quantity: line.quantity,
      unitPrice: line.unitPrice,
      subtotal: line.subtotal.toFixed(),
      adjustedSubtotal: adjusted.toFixed(),
    }];
  });
  return { items, detailsDiscountTotal: detailsDiscountTotal.toFixed() };
}

function normalizeInvoice(input: unknown): InvosInvoice | null {
  const invoice = object(input);
  const currency = text(invoice.currency ?? invoice.currency_code, 8).toUpperCase();
  if (currency && currency !== 'TWD' && currency !== 'NTD') return null;

  const invoiceNumber = text(invoice.invoice_number ?? invoice.invoiceNumber ?? invoice.number ?? invoice.invNum, 40).toUpperCase();
  const providerIssuedAt = typeof invoice.invoice_datetime === 'string' ? invoice.invoice_datetime.trim() : '';
  const providerIssueDate = providerIssuedAt.length <= MAX_ISSUED_AT_LENGTH && INVOS_DATE_TIME.test(providerIssuedAt)
    ? taipeiDate(providerIssuedAt)
    : null;
  const issuedAt = providerIssueDate
    ? providerIssuedAt
    : text(invoice.issued_at ?? invoice.issuedAt ?? invoice.invoice_date ?? invoice.date ?? invoice.invDate, MAX_ISSUED_AT_LENGTH);
  const issueDate = providerIssueDate ?? taipeiDate(issuedAt);
  const providerPrice = money(invoice.price);
  const rawAmount = invoice.total_amount ?? invoice.totalAmount ?? invoice.amount ?? invoice.total;
  const invoiceTotal = providerPrice?.isInteger() && providerPrice.gte(0)
    ? providerPrice.toNumber()
    : money(rawAmount ?? object(invoice.payment).total)?.toNumber();
  if (!/^[A-Z]{2}\d{8}$/.test(invoiceNumber) || !issueDate || !isTwdAmount(invoiceTotal)) {
    throw providerFormatError();
  }

  const seller = object(invoice.seller);
  return {
    invoiceNumber,
    issueDate,
    issuedAt,
    sellerName: text(seller.name ?? invoice.seller_name ?? invoice.sellerName ?? invoice.merchant),
    sellerId: text(seller.tax_id ?? seller.identifier ?? seller.id ?? invoice.seller_id ?? invoice.sellerIdentifier, 32),
    invoiceTotal,
    ...normalizeItems(invoice.items ?? invoice.details ?? invoice.line_items),
  };
}

export function normalizeInvoicePage(value: unknown, page: number) {
  const root = object(value);
  const data = object(root.data ?? root.result ?? root);
  const raw = data.invoices ?? data.items ?? data.records ?? (Array.isArray(root.data) ? root.data : undefined);
  const paging = object(data.paging ?? root.paging);
  const currentPage = Number(paging.current_page);
  const totalPages = Number(paging.total_pages);
  const totalCount = Number(paging.total_count);
  if (!Array.isArray(raw) || currentPage !== page
    || !Number.isSafeInteger(totalPages) || totalPages < 0 || totalPages > MAX_PAGES
    || !Number.isSafeInteger(totalCount) || totalCount < 0 || totalCount > MAX_INVOICES
    || (page > totalPages && (page !== 1 || raw.length > 0 || totalCount !== 0))) {
    throw providerFormatError();
  }
  return {
    invoices: raw.flatMap((row) => {
      const invoice = normalizeInvoice(row);
      return invoice ? [invoice] : [];
    }),
    rawCount: raw.length,
    totalPages,
    totalCount,
  };
}

async function withInvos<T>(token: string, operation: (client: Client) => Promise<T>): Promise<T> {
  const deadline = AbortSignal.timeout(SYNC_TIMEOUT_MS);
  const transport = new StreamableHTTPClientTransport(new URL(INVOS_ENDPOINT), {
    requestInit: { headers: { Authorization: 'Bearer ' + token } },
    fetch: (input, init) => {
      const url = new URL(input instanceof Request ? input.url : input);
      if (url.href !== INVOS_ENDPOINT) return Promise.reject(new Error('Unexpected Invos endpoint'));
      const signal = init?.signal ? AbortSignal.any([deadline, init.signal]) : deadline;
      return fetch(input, { ...init, redirect: 'error', signal });
    },
  });
  const client = new Client({ name: 'AssetPilot', version: '1.0.0' });
  try {
    await client.connect(transport);
    return await operation(client);
  } catch (error) {
    if (error instanceof InvoiceError) throw error;
    if (error instanceof StreamableHTTPError && (error.code === 401 || error.code === 403)) {
      throw new InvoiceError('發票存摺金鑰無效或已到期，請重新設定', 422, 'InvoiceProviderAuthorization');
    }
    if (error instanceof StreamableHTTPError && error.code === 429) {
      throw new InvoiceError('發票存摺目前限制查詢頻率，請稍後再試', 503, 'InvoiceProviderRateLimit');
    }
    throw new InvoiceError('目前無法連線到發票存摺，請稍後再試', 502, 'InvoiceProviderUnavailable');
  } finally {
    if (transport.sessionId && !deadline.aborted) await transport.terminateSession().catch(() => {});
    await client.close().catch(() => {});
  }
}

async function callInvos(client: Client, name: string, args: Record<string, unknown> = {}) {
  const result = await client.callTool({ name, arguments: args }, undefined, { timeout: TOOL_TIMEOUT_MS });
  if (result.isError) throw providerFormatError();
  if (result.structuredContent) return result.structuredContent;

  const content = Array.isArray(result.content) ? result.content : [];
  for (const entry of content) {
    const block = object(entry);
    if (block.type !== 'text' || typeof block.text !== 'string') continue;
    try {
      return JSON.parse(block.text) as unknown;
    } catch {
      // Continue in case this is a descriptive block before the JSON result.
    }
  }
  throw providerFormatError();
}

async function currentPeriod(client: Client): Promise<string> {
  const result = object(await callInvos(client, 'get_current_invoice_period'));
  const period = object(result.data ?? result).period;
  if (!isInvoicePeriod(period)) throw providerFormatError();
  return period;
}

export async function verifyInvosToken(token: string): Promise<void> {
  await withInvos(token, currentPeriod);
}

export function fetchInvosInvoices(token: string, requestedPeriod?: string) {
  return withInvos(token, async (client) => {
    const activePeriod = await currentPeriod(client);
    const period = requestedPeriod ?? activePeriod;
    const invoices = new Map<string, InvosInvoice>();
    let expectedPages = 0;
    let expectedTotal = 0;
    let rawCount = 0;
    let page = 1;
    do {
      const result = await callInvos(client, 'list_invoices', { period, page });
      const parsed = normalizeInvoicePage(result, page);
      if (page === 1) {
        expectedPages = parsed.totalPages;
        expectedTotal = parsed.totalCount;
      }
      if (parsed.totalCount !== expectedTotal || parsed.totalPages !== expectedPages) throw providerFormatError();
      rawCount += parsed.rawCount;
      if (rawCount > expectedTotal) throw providerFormatError();
      for (const invoice of parsed.invoices) {
        const key = invoice.invoiceNumber + '/' + invoice.issueDate;
        if (invoices.has(key)) throw providerFormatError();
        invoices.set(key, invoice);
      }
      page += 1;
    } while (page <= expectedPages);
    if (rawCount !== expectedTotal) throw providerFormatError();
    return { period, invoices: [...invoices.values()] };
  });
}
