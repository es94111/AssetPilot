import { NextResponse } from "next/server";

export function appleLoginRetired() {
  return NextResponse.json(
    { error: "Apple 登入已停止提供，請改用 Google 或 Passkey", code: "apple_login_retired" },
    { status: 410, headers: { "Cache-Control": "no-store" } },
  );
}
