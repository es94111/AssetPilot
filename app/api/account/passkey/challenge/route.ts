import { NextResponse } from 'next/server';
import { requireAuth } from '../../../../../lib/apiHelpers';
import { issuePasskeyChallenge } from '@/lib/passkeyChallenge';
import { addMethodReauth } from '@/lib/reauth';

export async function GET(request: Request) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  // 同時回答新增 Passkey 之前要不要先驗證，網頁才不會登記到一半才被擋下。
  const reauth = addMethodReauth(auth);
  const { key, challenge } = issuePasskeyChallenge(auth.userId, { fresh: reauth === 'none' });
  return NextResponse.json({ key, challenge, reauth });
}
