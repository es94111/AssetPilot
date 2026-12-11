// app/api/v1/me/route.ts — 公開 API Token 對應使用者（任一有效 Token）
// 只回傳基本資料與此 Token 的 scopes；不含密碼雜湊、第三方登入 id、
// 管理員旗標等敏感欄位。
import { NextRequest, NextResponse } from 'next/server';
import { queryOne } from '../../../../lib/db';
import { requireApiToken, jsonNoStore } from '../../../../lib/apiTokenRequestAuth';

export async function GET(request: NextRequest) {
  const auth = requireApiToken(request, null);
  if (auth instanceof NextResponse) return auth;

  const user = queryOne(
    'SELECT id, email, display_name, timezone FROM users WHERE id = ?',
    [auth.userId],
  ) as {
    id: string;
    email: string;
    display_name: string | null;
    timezone: string | null;
  } | null;
  if (!user) {
    return jsonNoStore({ error: '使用者不存在', code: 'NotFound' }, { status: 404 });
  }
  return jsonNoStore({
    user: {
      id: String(user.id),
      email: String(user.email),
      displayName: user.display_name ? String(user.display_name) : null,
      timezone: user.timezone ? String(user.timezone) : 'Asia/Taipei',
    },
    token: {
      id: auth.tokenId,
      name: auth.name,
      scopes: auth.scopes,
    },
  });
}
