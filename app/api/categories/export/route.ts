import { NextRequest, NextResponse } from 'next/server';
import { requireAuth } from '../../../../lib/apiHelpers';
import { queryAll, queryAllInKeysetPages, queryOne } from '../../../../lib/db';
import { buildCsv, auditActor, writeOperationAudit } from '../../../../lib/auditHelpers';
import { getRequestIpFromHeaders } from '../../../../lib/loginHelpers';
import {
  createXlsxExportResponse,
  resolveExportFormat,
  type XlsxColumn,
} from '../../../../lib/xlsxExport';

export const runtime = 'nodejs';

type CategoryType = 'income' | 'expense';

interface CategoryExportRow {
  id: string;
  name: string | null;
  type: CategoryType | string | null;
  color: string | null;
  parent_id: string | null;
}

type CsvCell = string | number;

function asRows<T>(rows: Array<Record<string, string | number | null>>): T[] {
  return rows as unknown as T[];
}

function normalizeHexColor(c: unknown): string {
  if (!c || typeof c !== 'string') return '';
  if (/^#[0-9A-Fa-f]{6}$/.test(c)) return c.toUpperCase();
  if (/^#[0-9A-Fa-f]{3}$/.test(c)) {
    return ('#' + c[1] + c[1] + c[2] + c[2] + c[3] + c[3]).toUpperCase();
  }
  return c;
}

async function* streamCategoryExportRows(userId: string): AsyncGenerator<CsvCell[]> {
  const parents = queryAllInKeysetPages(
    `SELECT type, name, color, COALESCE(sort_order, 0) AS export_cursor_sort_order, id AS export_cursor_id
     FROM categories
     WHERE user_id = ? AND (parent_id IS NULL OR parent_id = '')`,
    [userId],
    {
      cursorColumns: ['COALESCE(sort_order, 0)', 'name', 'id'],
      orderBy: ['COALESCE(sort_order, 0)', 'name', 'id'],
      direction: 'ASC',
      cursorFromRow: (row) => [row.export_cursor_sort_order, row.name, row.export_cursor_id],
    },
  );
  for await (const parent of parents) {
    yield [parent.type === 'income' ? '收入' : '支出', parent.name || '', '', normalizeHexColor(parent.color)];
  }

  const children = queryAllInKeysetPages(
    `SELECT c.type, c.name, c.color, p.name AS parent_name,
      COALESCE(c.sort_order, 0) AS export_cursor_sort_order, c.id AS export_cursor_id
     FROM categories c
     LEFT JOIN categories p ON p.id = c.parent_id AND p.user_id = c.user_id
     WHERE c.user_id = ? AND c.parent_id IS NOT NULL AND c.parent_id <> ''`,
    [userId],
    {
      cursorColumns: ['COALESCE(c.sort_order, 0)', 'c.name', 'c.id'],
      orderBy: ['COALESCE(c.sort_order, 0)', 'c.name', 'c.id'],
      direction: 'ASC',
      cursorFromRow: (row) => [row.export_cursor_sort_order, row.name, row.export_cursor_id],
    },
  );
  for await (const child of children) {
    yield [child.type === 'income' ? '收入' : '支出', child.name || '', child.parent_name || '', normalizeHexColor(child.color)];
  }
}

export async function GET(request: NextRequest) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { searchParams } = new URL(request.url);
  const format = resolveExportFormat(searchParams.get('format'));

  try {
    const headers = ['類型', '分類名稱', '上層分類', '顏色'];
    const userRow = queryOne('SELECT is_admin FROM users WHERE id = ?', [auth.actorUserId]);
    const ipAddress = getRequestIpFromHeaders(request.headers);
    const userAgent = request.headers.get('user-agent') || '';
    const role = userRow?.is_admin ? 'admin' : 'user';

    if (format === 'xlsx') {
      const columns: XlsxColumn[] = [
        { header: '類型', type: 'text' },
        { header: '分類名稱', type: 'text' },
        { header: '上層分類', type: 'text' },
        { header: '顏色', type: 'text' },
      ];
      return createXlsxExportResponse({
        columns,
        rows: streamCategoryExportRows(auth.userId),
        filenamePrefix: 'categories',
        audit: { ...auditActor(auth), role, action: 'export_categories', ipAddress, userAgent },
      });
    }

    const cats = asRows<CategoryExportRow>(queryAll(
      "SELECT * FROM categories WHERE user_id = ? ORDER BY (parent_id IS NULL OR parent_id = '') DESC, sort_order ASC, name ASC",
      [auth.userId]
    ));
    const idMap: Record<string, CategoryExportRow> = {};
    cats.forEach(c => { idMap[c.id] = c; });
    const parents = cats.filter(c => !c.parent_id);
    const children = cats.filter(c => c.parent_id);
    const dataRows: CsvCell[][] = [];
    parents.forEach(p => {
      dataRows.push([p.type === 'income' ? '收入' : '支出', p.name || '', '', normalizeHexColor(p.color || '')]);
    });
    children.forEach(c => {
      const parent = idMap[c.parent_id || ''];
      dataRows.push([c.type === 'income' ? '收入' : '支出', c.name || '', parent?.name || '', normalizeHexColor(c.color || '')]);
    });

    const csv = buildCsv(headers, dataRows);
    const filename = `categories-${new Date().toISOString().slice(0, 10).replace(/-/g, '')}.csv`;

    writeOperationAudit({
      ...auditActor(auth),
      role,
      action: 'export_categories',
      ipAddress,
      userAgent,
      result: 'success',
      isAdminOperation: false,
      metadata: { rows: dataRows.length, byteSize: Buffer.byteLength(csv, 'utf8'), format: 'csv' },
    });

    return new Response(csv, {
      headers: {
        'Content-Type': 'text/csv; charset=utf-8',
        'Content-Disposition': `attachment; filename="${filename}"`,
      },
    });
  } catch (e) {
    console.error('export_categories failed', e);
    return NextResponse.json({ error: '匯出失敗', message: String(e instanceof Error ? e.message : e) }, { status: 500 });
  }
}
