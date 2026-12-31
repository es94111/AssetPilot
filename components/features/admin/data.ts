/** 後台各區讀到的資料。欄位和伺服器的回應相同，沒有任何密碼或金鑰的內容。 */

export interface Settings {
  publicRegistration: boolean;
  allowedRegistrationEmails: string[];
  adminIpAllowlist: string[];
  transactionPhotoStorage: 'local' | 's3' | null;
  transactionPhotoMaxBytes: number | null;
  stockAutoUpdateEnabled: boolean;
  stockAutoUpdateIntervalMin: number;
  stockAutoUpdateLastRun: number;
  stockAutoUpdateLastSummary: string;
  /** 誰寄的帳本邀請可以讓不在名單上的人建立帳號。由環境變數決定，這裡只能看。 */
  invitedRegistration: 'admin' | 'member' | 'none';
}
export interface User { id: string; email: string; displayName: string; createdAt: string | null; googleId: string; appleLinked?: boolean; isAdmin: boolean; adminRole: string; isSuperAdmin: boolean }
export interface EmailProviders { primary: string; fallback: string; configured: { smtp: boolean; resend: boolean } }
export interface PushKey { enabled: boolean }
export interface ServerTime { realNow: number; offsetMs: number; timezone: string; uptimeSeconds: number }
export interface Schedule { id: string; userId: string; freq: 'daily' | 'weekly' | 'monthly'; hour: number; minute?: number; weekday: number; dayOfMonth: number; enabled: boolean; notifyEmail: boolean; lastRun: number; lastSummary: string }
export interface Login { id: string; loginAt: number; ipAddress: string; country: string; loginMethod: string; device: string; userAgent: string; email?: string; displayName?: string; isSuccess?: boolean; failureReason?: string }
export interface AuditLog { id: string; user_id: string; role: string; action: string; ip_address: string; user_agent: string; timestamp: string; result: string; metadata: unknown }
export interface AuditPage { data: AuditLog[]; total: number; page: number; totalPages: number }
export interface Cert { validFrom?: string; validTo?: string; error?: string }
export interface Certs { originCert: Cert | null; originKeyExists: boolean; originCa: Cert | null }
export interface MegaStatus { configured: boolean; bucket: string }
export interface PhotoStorage { s3: { configured: boolean; bucket: string }; maxBytes: number; encryptionEnabled: boolean }
export interface NotificationAi { endpoint: string; model: string; enabled: boolean; version: number; hasApiKey: boolean; canStoreKey: boolean }

export const PURPOSES = ['jwt', 'api-token', 'photo'] as const;
export type Purpose = (typeof PURPOSES)[number];
export interface KeySchedule { purpose: Purpose; enabled: boolean; paused: boolean; intervalDays: number; nextRunAt: number; lastCompletedAt: number; lastErrorCode: string; lastErrorAt: number }
export interface Rotation { id: string; purpose: Purpose; status: string; scanned: number; reencrypted: number; updatedAt: number; lastErrorCode: string }
export interface Readiness { rotationId: string; expectedCount: number; observedCount: number; readyCount: number; pendingCount: number; failedCount: number }
export interface KeyStatus {
  keyringEnabled: boolean;
  keyringErrorCode: string;
  expectedInstanceCount: number;
  backupConfirmedAt: number;
  freshInstanceCount: number;
  instances: { id: string; lastSeenAt: number; keyringEnabled: boolean; online: boolean }[];
  schedules: KeySchedule[];
  activeKeys: { kid: string; purpose: Purpose; status: string; createdAt: number }[];
  rotations: Rotation[];
  readiness: Readiness[];
}

/** 每一區的網址。首頁和分區讀同一份，回到首頁時不必重讀。 */
export const API = {
  settings: '/api/admin/system-settings',
  users: '/api/admin/users',
  email: '/api/admin/email-providers',
  push: '/api/push/public-key',
  time: '/api/admin/server-time',
  schedules: '/api/admin/report-schedules',
  logins: '/api/admin/login-audit',
  ownLogins: '/api/admin/login-audit?scope=admin-self',
  audit: '/api/admin/data-audit',
  retention: '/api/admin/data-audit/retention',
  /** 最近一次有人下載整站備份或上傳到 MEGA S4。 */
  lastBackup: '/api/admin/data-audit?action=download_backup,mega_s4_backup&result=success&pageSize=1',
  certs: '/api/admin/certs',
  photos: '/api/transactions/attachments/storage',
  ai: '/api/admin/notification-ai',
  keys: '/api/admin/keyring-rotation',
  mega: '/api/database/mega-s4',
  restic: '/api/database/restic',
} as const;

export type Role = 'user' | 'readonly' | 'super';
export const roleOf = (user: Pick<User, 'isAdmin' | 'adminRole' | 'isSuperAdmin'>): Role =>
  !user.isAdmin ? 'user' : user.adminRole === 'readonly' || user.isSuperAdmin === false ? 'readonly' : 'super';

/** 還沒做完的輪替。同一種用途同時只會有一個。 */
export const activeRotation = (status: KeyStatus, purpose: Purpose) =>
  status.rotations.find((item) => item.purpose === purpose && ['prepared', 'running', 'paused'].includes(item.status));

/** 寄送或更新的摘要裡有沒有失敗。摘要是伺服器寫的一句話。 */
export const summaryFailed = (summary: string) => /錯誤：|寄送失敗|更新失敗/.test(summary);
