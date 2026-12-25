// lib/sentryPrivacy.ts — Web／伺服器端 Sentry 的隱私設定與事件遮蔽。
//
// AssetPilot 是財務 App，Sentry 只用於錯誤與效能診斷，不收集使用者身分、
// Cookie、請求標頭／內文、query string 或本機變數。@sentry/nextjs v11 的
// dataCollection 預設會收集上述資料，因此三個 runtime（browser／server／edge）
// 都必須套用這裡的完整關閉設定；beforeSend／beforeBreadcrumb／beforeSendSpan
// 再做第二層遮蔽，避免手動埋點或 SDK 預設值把機敏資料帶出去。
//
// 本模組不 import Sentry runtime，只用型別與純函式，方便單元測試直接驗證。

/** 與 Sentry Breadcrumb 相容的最小結構（避免綁定 SDK 內部型別匯出）。 */
export interface SentryBreadcrumbLike {
  category?: string;
  data?: Record<string, unknown>;
}

/** 與 Sentry SpanJSON 相容的最小結構。 */
export interface SentrySpanLike {
  name?: string;
  op?: string;
  description?: string;
  data?: Record<string, unknown>;
  attributes?: Record<string, unknown>;
}

/** 與 Sentry ErrorEvent 相容的最小結構。 */
export interface SentryEventLike {
  user?: unknown;
  request?: {
    url?: string;
    headers?: Record<string, string>;
    cookies?: unknown;
    data?: unknown;
    query_string?: unknown;
    fragment?: unknown;
  };
  breadcrumbs?: SentryBreadcrumbLike[];
}

/**
 * 完整關閉 SDK 自動收集。欄位逐一列出（不省略），SDK 未來新增收集類別時，
 * 型別檢查會提醒重新評估，而不是默默沿用新預設值。
 */
export const SENTRY_DATA_COLLECTION = {
  userInfo: false,
  cookies: false,
  httpHeaders: { request: false, response: false },
  httpBodies: [] as never[],
  urlQueryParams: false,
  graphQL: { document: false, variables: false },
  genAI: { inputs: false, outputs: false },
  mcp: { inputs: false, outputs: false },
  databaseQueryData: false,
  queues: false,
  stackFrameVariables: false,
  frameContextLines: 0,
};

/** 效能取樣率預設值：保守取樣，避免免費額度被交易事件吃光。 */
export const SENTRY_DEFAULT_TRACES_SAMPLE_RATE = 0.1;

/** 解析環境變數的取樣率；未設定或不合法時用預設值，合法值夾在 0–1。 */
export function parseSentryTracesSampleRate(
  value: string | undefined,
  fallback: number = SENTRY_DEFAULT_TRACES_SAMPLE_RATE,
): number {
  if (value === undefined || value.trim() === '') return fallback;
  const parsed = Number(value);
  if (!Number.isFinite(parsed)) return fallback;
  return Math.min(1, Math.max(0, parsed));
}

/** 移除 URL 的 query string 與 fragment（搜尋關鍵字、token 都可能出現在那裡）。 */
export function stripUrlQueryAndFragment(url: string): string {
  const queryIndex = url.indexOf('?');
  const fragmentIndex = url.indexOf('#');
  const cut = [queryIndex, fragmentIndex].filter((index) => index >= 0);
  return cut.length === 0 ? url : url.slice(0, Math.min(...cut));
}

const SENSITIVE_HEADER_NAMES = new Set([
  'authorization',
  'cookie',
  'set-cookie',
  'x-api-key',
  'x-auth-token',
  'x-ledger-id',
]);

function scrubHeaders(
  headers: Record<string, string> | undefined,
): Record<string, string> | undefined {
  if (!headers) return headers;
  const scrubbed: Record<string, string> = {};
  for (const [name, value] of Object.entries(headers)) {
    const lower = name.toLowerCase();
    if (!SENSITIVE_HEADER_NAMES.has(lower)) {
      scrubbed[name] = lower === 'referer' ? stripUrlQueryAndFragment(value) : value;
    }
  }
  return scrubbed;
}

function scrubRecord(record: Record<string, unknown> | undefined): void {
  if (!record) return;
  for (const key of Object.keys(record)) {
    const lower = key.toLowerCase();
    if (
      lower === 'http.query' ||
      lower === 'http.fragment' ||
      lower === 'url.query' ||
      lower === 'url.fragment' ||
      lower.endsWith('.query_string') ||
      lower === 'query_string' ||
      lower === 'querystring' ||
      lower.startsWith('user.') ||
      // DOM selector 屬性（如 browser.web_vital.inp.target）含 aria-label，
      // 可能帶交易金額／分類／日期；一律移除。
      /(target|selector|element|dom)/.test(lower) ||
      (typeof record[key] === 'string' &&
        /(aria-label|title)=/.test(record[key] as string))
    ) {
      delete record[key];
    } else if (typeof record[key] === 'string' && lower.includes('url')) {
      record[key] = stripUrlQueryAndFragment(record[key] as string);
    }
  }
}

/**
 * beforeBreadcrumb：console 麵包屑整筆丟棄——伺服器啟動 log 可能含一次性
 * 初始化憑證等機敏內容，message 與 arguments 都不能送出。其餘麵包屑
 * 清掉 http query／fragment 與完整 URL 參數。
 */
export function scrubSentryBreadcrumb<T extends SentryBreadcrumbLike>(
  breadcrumb: T,
): T | null {
  // console：log 可能含一次性初始化憑證；ui.*：DOM 麵包屑 message 含
  // aria-label／title，可能帶交易金額、分類、日期等財務明細。
  if (
    breadcrumb.category === 'console' ||
    breadcrumb.category?.startsWith('ui.')
  ) {
    return null;
  }
  if (breadcrumb.data) {
    scrubRecord(breadcrumb.data);
    // 換頁的來源和目的地用 from、to 表示，不含 url 這個字。
    if (breadcrumb.category === 'navigation') {
      for (const key of ['from', 'to']) {
        const value = breadcrumb.data[key];
        if (typeof value === 'string') breadcrumb.data[key] = stripUrlQueryAndFragment(value);
      }
    }
  }
  return breadcrumb;
}

/** beforeSendSpan：清掉 span 屬性中的 query／fragment。 */
export function scrubSentrySpan<T extends SentrySpanLike>(span: T): T {
  if (span.name) {
    span.name = stripUrlQueryAndFragment(span.name);
  }
  if (typeof span.description === 'string') {
    span.description = /(aria-label|title)=/.test(span.description)
      ? span.op ?? 'span'
      : stripUrlQueryAndFragment(span.description);
  }
  if (span.data) {
    scrubRecord(span.data);
  }
  if (span.attributes) {
    scrubRecord(span.attributes);
  }
  return span;
}

/**
 * beforeSend：送出前最後遮蔽。
 * - 移除 user 識別（id／email／username／ip）
 * - 移除 request 的 cookie、機敏標頭、query string、fragment 與請求內文
 * - request／麵包屑 URL 只留路徑部分
 */
export function scrubSentryEvent<T extends SentryEventLike>(event: T): T {
  delete event.user;

  if (event.request) {
    delete event.request.cookies;
    delete event.request.data;
    delete event.request.query_string;
    event.request.headers = scrubHeaders(event.request.headers);
    if (event.request.url) {
      event.request.url = stripUrlQueryAndFragment(event.request.url);
    }
    // fragment 不是 request 的標準欄位，但部分整合會附加。
    delete event.request.fragment;
  }

  if (event.breadcrumbs) {
    event.breadcrumbs = event.breadcrumbs
      .map(scrubSentryBreadcrumb)
      .filter((breadcrumb) => breadcrumb !== null);
  }

  return event;
}
