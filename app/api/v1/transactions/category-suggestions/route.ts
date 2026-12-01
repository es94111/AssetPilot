import { NextRequest, NextResponse } from 'next/server';
import { hasScope } from '../../../../../lib/apiTokenCore';
import {
  jsonNoStore, ledgerScopeError, readJsonBody, readRequestedLedgerId, requireApiToken,
} from '../../../../../lib/apiTokenRequestAuth';
import {
  getBankBackfillCategorySuggestions, type BankCategoryItem,
} from '../../../../../lib/bankBackfillCategorySuggestions';
import { resolveLedgerScope } from '../../../../../lib/ledgerScope';
import { isSmartAssistEnabled } from '../../../../../lib/smartAssist';
import { isValidIsoDate } from '../../../../../lib/userTime';

const MAX_ITEMS = 100;

function parseItems(input: unknown): BankCategoryItem[] | null {
  if (!Array.isArray(input) || input.length === 0 || input.length > MAX_ITEMS) return null;

  const items: BankCategoryItem[] = [];
  const keys = new Set<string>();
  for (const item of input) {
    if (!item || typeof item !== 'object' || Array.isArray(item)) return null;
    const { key, merchant, date } = item as Record<string, unknown>;
    if (typeof key !== 'string' || !key.trim() || key.length > 64 || keys.has(key) ||
        typeof merchant !== 'string' || merchant.length > 200 ||
        typeof date !== 'string' || !isValidIsoDate(date)) return null;
    keys.add(key);
    items.push({ key, merchant, date });
  }
  return items;
}

export async function POST(request: NextRequest) {
  const auth = requireApiToken(request, 'transactions:read');
  if (auth instanceof NextResponse) return auth;
  if (!hasScope(auth.scopes, 'categories:read')) {
    return jsonNoStore({
      error: '此 API Token 缺少必要權限範圍：categories:read',
      code: 'InsufficientScope',
    }, { status: 403 });
  }

  const parsed = await readJsonBody<{ items?: unknown; ledgerId?: string }>(request);
  if (!parsed.ok) return parsed.response;
  const items = parseItems(parsed.body.items);
  if (!items) {
    return jsonNoStore({
      error: '請提供 1 至 100 筆交易，填寫不重複的 key、商家與有效的消費日期',
      code: 'ValidationError',
      field: 'items',
    }, { status: 400 });
  }

  const scope = resolveLedgerScope({
    userId: auth.userId,
    ledgerId: readRequestedLedgerId(request, parsed.body),
  });
  if (!scope.ok) return ledgerScopeError(scope.reason);

  const enabled = isSmartAssistEnabled(auth.userId);
  return jsonNoStore({
    enabled,
    items: enabled
      ? getBankBackfillCategorySuggestions(scope.dataOwnerId, items)
      : items.map(({ key }) => ({ key, autoCategoryId: null, suggestions: [] })),
  });
}
