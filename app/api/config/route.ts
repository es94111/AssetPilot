// @ts-nocheck
import { NextResponse } from "next/server";
import { DatabaseUnavailableError } from "../../../lib/db";
import { getSystemSettings, getUserCount } from "../../../lib/loginHelpers";
import { isTurnstileConfigured } from "../../../lib/turnstile";
import { getWebLoginConfig } from "../../../lib/webLoginConfig";

const APPLE_CLIENT_ID = process.env.APPLE_CLIENT_ID || "";

export async function GET() {
  try {
    const settings = getSystemSettings();
    const userCount = getUserCount();
    // Local email/password registration is disabled. This flag is kept false so
    // older clients do not render the retired password registration screen.
    const oauthRegistrationEnabled =
      userCount === 0 ||
      settings.publicRegistration ||
      settings.allowedRegistrationEmails.length > 0;
    const webLoginConfig = getWebLoginConfig();
    return NextResponse.json({
      ...webLoginConfig,
      turnstileEnabled: Boolean(webLoginConfig.turnstileSiteKey),
      turnstileVerificationEnabled: isTurnstileConfigured(),
      appleClientId: APPLE_CLIENT_ID || null,
      appleEnabled: !!APPLE_CLIENT_ID,
      registrationEnabled: false,
      oauthRegistrationEnabled,
      publicRegistration: settings.publicRegistration,
      allowlistEnabled: settings.allowedRegistrationEmails.length > 0,
    });
  } catch (error) {
    if (error instanceof DatabaseUnavailableError) {
      return NextResponse.json(
        {
          error: "資料庫連線暫時不可用，請稍後再試",
          code: error.code,
        },
        {
          status: 503,
          headers: { "Retry-After": "5", "Cache-Control": "no-store" },
        },
      );
    }
    throw error;
  }
}
