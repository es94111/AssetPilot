// lib/adminSafeUpdates.ts — 管理員端點「省略欄位不得提升權限／清空設定」的純函式決策。
// 零相依，供 route 使用並可單元測試（不需 DATABASE_URL）。

export type AdminRole = "" | "readonly" | "super";

export interface AdminRoleUpdateInput {
  isAdmin: boolean;
  /** body 是否明確提供 adminRole（hasOwnProperty）。 */
  adminRoleProvided: boolean;
  adminRole?: unknown;
  currentIsAdmin: boolean;
  currentAdminRole?: string | null;
}

export type AdminRoleUpdateResult =
  | { ok: true; adminRole: AdminRole }
  | { ok: false; error: string };

/**
 * 決定 PUT /api/admin/users/[id] 要寫入的 admin_role。
 * - 明確提供 adminRole 時必須嚴格為 readonly／super（大小寫可正規化），其餘一律拒絕，
 *   絕不把無效值默默當成 super。
 * - 省略 adminRole 且 isAdmin=true：目標原本已是管理員時保留其原層級；
 *   原本非管理員時只給最低權限 readonly，絕不預設 super。
 * - isAdmin=false 時一律寫空字串，不留潛伏的 super。
 */
export function resolveAdminRoleUpdate(
  input: AdminRoleUpdateInput,
): AdminRoleUpdateResult {
  if (input.adminRoleProvided) {
    if (typeof input.adminRole !== "string") {
      return { ok: false, error: "adminRole 必須為 readonly 或 super" };
    }
    const normalized = input.adminRole.trim().toLowerCase();
    if (normalized !== "readonly" && normalized !== "super") {
      return { ok: false, error: "adminRole 必須為 readonly 或 super" };
    }
    if (!input.isAdmin) return { ok: true, adminRole: "" };
    return { ok: true, adminRole: normalized };
  }
  if (!input.isAdmin) return { ok: true, adminRole: "" };
  if (input.currentIsAdmin) {
    // 既有管理員保留原層級；歷史資料非 readonly 者依既有語意視為 super。
    const current = String(input.currentAdminRole || "")
      .trim()
      .toLowerCase();
    return { ok: true, adminRole: current === "readonly" ? "readonly" : "super" };
  }
  return { ok: true, adminRole: "readonly" };
}

/** 非管理員的 adminRole 一律為空字串，避免空值被解讀／顯示為 super。 */
export function displayAdminRole(
  isAdmin: boolean,
  adminRole: string | null | undefined,
): AdminRole {
  if (!isAdmin) return "";
  return String(adminRole || "").trim().toLowerCase() === "readonly"
    ? "readonly"
    : "super";
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function has(body: Record<string, unknown>, key: string): boolean {
  return Object.prototype.hasOwnProperty.call(body, key);
}

export interface SystemSettingsUpdate {
  publicRegistration?: boolean;
  /** 原始清單值（字串陣列或換行分隔字串），由 route 以既有 parse helper 正規化。 */
  allowedRegistrationEmails?: string | string[];
  adminIpAllowlist?: string | string[];
  routeAuditMode?: "security" | "extended" | "minimal";
  transactionPhotoStorage?: "" | "local" | "s3";
  transactionPhotoMaxBytes?: number;
  stockAutoUpdateEnabled?: boolean;
  stockAutoUpdateIntervalMin?: number;
}

export type SystemSettingsUpdateResult =
  | { ok: true; updates: SystemSettingsUpdate; providedFields: string[] }
  | { ok: false; error: string };

function parseStringListField(
  value: unknown,
  field: string,
): { ok: true; value: string | string[] } | { ok: false; error: string } {
  if (typeof value === "string") return { ok: true, value };
  if (
    Array.isArray(value) &&
    value.every((item) => typeof item === "string")
  ) {
    return { ok: true, value: value as string[] };
  }
  return { ok: false, error: `${field} 必須為字串陣列` };
}

/**
 * 解析 PUT /api/admin/system-settings 的部分更新：只回傳 body 明確提供的欄位，
 * 省略的欄位（尤其 publicRegistration／允許清單／IP 白名單）不得被重置。
 * 型別錯誤一律拒絕；空 body 或無已知欄位也拒絕，避免假成功。
 */
export function parseSystemSettingsUpdate(
  body: unknown,
): SystemSettingsUpdateResult {
  if (!isPlainObject(body)) {
    return { ok: false, error: "請求內容必須為 JSON 物件" };
  }
  const updates: SystemSettingsUpdate = {};
  const providedFields: string[] = [];

  if (has(body, "publicRegistration")) {
    if (typeof body.publicRegistration !== "boolean") {
      return { ok: false, error: "publicRegistration 必須為布林值" };
    }
    updates.publicRegistration = body.publicRegistration;
    providedFields.push("publicRegistration");
  }
  for (const field of ["allowedRegistrationEmails", "adminIpAllowlist"] as const) {
    if (!has(body, field)) continue;
    const parsed = parseStringListField(body[field], field);
    if (!parsed.ok) return parsed;
    updates[field] = parsed.value;
    providedFields.push(field);
  }
  if (has(body, "routeAuditMode")) {
    const candidate = body.routeAuditMode;
    if (
      candidate !== "security" &&
      candidate !== "extended" &&
      candidate !== "minimal"
    ) {
      return {
        ok: false,
        error: "routeAuditMode 必須為 security、extended 或 minimal",
      };
    }
    updates.routeAuditMode = candidate;
    providedFields.push("routeAuditMode");
  }
  if (has(body, "transactionPhotoStorage")) {
    const candidate =
      typeof body.transactionPhotoStorage === "string"
        ? body.transactionPhotoStorage.trim()
        : null;
    if (candidate !== "" && candidate !== "local" && candidate !== "s3") {
      return {
        ok: false,
        error: "transactionPhotoStorage 必須為 local、s3 或空字串",
      };
    }
    updates.transactionPhotoStorage = candidate;
    providedFields.push("transactionPhotoStorage");
  }
  if (has(body, "transactionPhotoMaxBytes")) {
    const candidate = body.transactionPhotoMaxBytes;
    if (
      typeof candidate !== "number" ||
      !Number.isInteger(candidate) ||
      candidate < 0
    ) {
      return {
        ok: false,
        error: "transactionPhotoMaxBytes 必須為非負整數（0 表示使用預設 10 MiB）",
      };
    }
    updates.transactionPhotoMaxBytes = candidate;
    providedFields.push("transactionPhotoMaxBytes");
  }
  if (has(body, "stockAutoUpdateEnabled")) {
    if (typeof body.stockAutoUpdateEnabled !== "boolean") {
      return { ok: false, error: "stockAutoUpdateEnabled 必須為布林值" };
    }
    updates.stockAutoUpdateEnabled = body.stockAutoUpdateEnabled;
    providedFields.push("stockAutoUpdateEnabled");
  }
  if (has(body, "stockAutoUpdateIntervalMin")) {
    const candidate = body.stockAutoUpdateIntervalMin;
    if (
      typeof candidate !== "number" ||
      !Number.isInteger(candidate) ||
      candidate < 1 ||
      candidate > 1440
    ) {
      return {
        ok: false,
        error: "stockAutoUpdateIntervalMin 必須為 1 ~ 1440 的整數（分鐘）",
      };
    }
    updates.stockAutoUpdateIntervalMin = candidate;
    providedFields.push("stockAutoUpdateIntervalMin");
  }

  if (providedFields.length === 0) {
    return { ok: false, error: "必須提供至少一個要更新的設定欄位" };
  }
  return { ok: true, updates, providedFields };
}

export const LEGACY_REPORT_SCHEDULE_FREQS = [
  "off",
  "daily",
  "weekly",
  "monthly",
] as const;
export type LegacyReportScheduleFreq =
  (typeof LEGACY_REPORT_SCHEDULE_FREQS)[number];

export interface LegacyReportScheduleState {
  freq: LegacyReportScheduleFreq;
  hour: number;
  weekday: number;
  dayOfMonth: number;
  userIds: string[];
}

export type LegacyReportScheduleUpdateResult =
  | {
      ok: true;
      next: LegacyReportScheduleState;
      /** body 是否明確提供 userIds；省略時不得停用任何人的排程。 */
      userIdsProvided: boolean;
      providedFields: string[];
    }
  | { ok: false; error: string };

function parseBoundedInt(
  value: unknown,
  field: string,
  min: number,
  max: number,
): { ok: true; value: number } | { ok: false; error: string } {
  if (
    typeof value !== "number" ||
    !Number.isInteger(value) ||
    value < min ||
    value > max
  ) {
    return { ok: false, error: `${field} 必須為 ${min} ~ ${max} 的整數` };
  }
  return { ok: true, value };
}

/**
 * 解析舊版 PUT /api/admin/report-schedule 的部分更新：省略欄位保留現值，
 * 提供值嚴格驗證（不再 clamp 靜默修正）。userIds 省略時保留現有清單，
 * 且呼叫端不得據此停用任何人；只有明確提供陣列才做完整目標清單同步。
 */
export function parseLegacyReportScheduleUpdate(
  body: unknown,
  current: LegacyReportScheduleState,
  maxTargets: number,
): LegacyReportScheduleUpdateResult {
  if (!isPlainObject(body)) {
    return { ok: false, error: "請求內容必須為 JSON 物件" };
  }
  const next: LegacyReportScheduleState = {
    ...current,
    userIds: [...current.userIds],
  };
  const providedFields: string[] = [];

  if (has(body, "freq")) {
    if (
      typeof body.freq !== "string" ||
      !(LEGACY_REPORT_SCHEDULE_FREQS as readonly string[]).includes(body.freq)
    ) {
      return {
        ok: false,
        error: "freq 必須為 off、daily、weekly 或 monthly",
      };
    }
    next.freq = body.freq as LegacyReportScheduleFreq;
    providedFields.push("freq");
  }
  const numericFields = [
    ["hour", 0, 23],
    ["weekday", 0, 6],
    ["dayOfMonth", 1, 28],
  ] as const;
  for (const [field, min, max] of numericFields) {
    if (!has(body, field)) continue;
    const parsed = parseBoundedInt(body[field], field, min, max);
    if (!parsed.ok) return parsed;
    next[field] = parsed.value;
    providedFields.push(field);
  }

  const userIdsProvided = has(body, "userIds");
  if (userIdsProvided) {
    if (
      !Array.isArray(body.userIds) ||
      !body.userIds.every((item) => typeof item === "string")
    ) {
      return { ok: false, error: "userIds 必須為字串陣列" };
    }
    const cleanIds = [
      ...new Set(
        (body.userIds as string[]).map((s) => s.trim()).filter(Boolean),
      ),
    ];
    if (cleanIds.length > maxTargets) {
      return { ok: false, error: `單次最多指定 ${maxTargets} 位使用者` };
    }
    next.userIds = cleanIds;
    providedFields.push("userIds");
  }

  if (providedFields.length === 0) {
    return { ok: false, error: "必須提供至少一個要更新的排程欄位" };
  }
  return { ok: true, next, userIdsProvided, providedFields };
}
