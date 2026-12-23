// 階段 1.1 與 1.14 的標準答案：時區、月曆、幣別、來源網址、工作交接與 Sentry 隱私規則。
// 由 gen.mjs 在沒有真實設定的子程序執行，答案全部由現行 TypeScript 函式計算。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const [repo, out] = process.argv.slice(2);
const lib = (name) => import(pathToFileURL(path.join(repo, 'lib', name + '.ts')).href);
const save = (name, rows) => {
  assert(rows.length >= 2000, name + ' needs at least 2000 cases');
  fs.writeFileSync(path.join(out, name + '.json'), JSON.stringify(rows));
  console.log(name, rows.length);
};
const series = (n, fn) => Array.from({ length: n }, (_, i) => fn(i));
const cross = (...lists) => lists.reduce((rows, list) => rows.flatMap((row) => list.map((v) => [...row, v])), [[]]);
const attempt = (fn) => {
  try {
    return fn();
  } catch {
    return null;
  }
};
const setEnv = (values) => {
  for (const [name, value] of Object.entries(values)) {
    if (value === '') delete process.env[name];
    else process.env[name] = value;
  }
};

// 時區名稱：清單中的每一個名稱，加上大小寫變化、時差寫法與必須拒絕的輸入。
const time = await lib('userTime');
const listed = fs
  .readFileSync(path.join(repo, 'server/internal/usertime/zones.txt'), 'utf8')
  .split(/\s+/)
  .filter(Boolean)
  .map((line) => line.split('=')[0]);
// 只用已經過去的時刻。各國陸續修改未來的規則，主機、Node 與 Go 內嵌的時區資料版本不同時答案會不一樣。
const instants = ['2024-02-29T16:00:00Z', '2025-03-09T10:00:00Z', '2025-07-01T00:30:00Z', '2025-12-31T23:59:59Z'];
const zoneNames = [
  ...listed.flatMap((name) => [name, name.toLowerCase(), name.toUpperCase()]),
  ...cross(['+', '-', '\u2212'], ['00', '05', '08', '14', '23', '24'], ['', '00', ':00', ':30', '45', ':60']).map((p) => p.join('')),
  '', 'Local', 'local', 'Factory', 'Etc/Unknown', 'Z', 'z', 'UTC+8', 'UTC-7', 'GMT+8', 'GMT+0', 'GMT-0', 'gmt+0', 'utc+8', '+8', '+08:00:00',
  ' Asia/Taipei', 'Asia/Taipei ', 'Asia/Hanoi', 'Asia/../Asia/Taipei', '/etc/localtime', 'posix/Asia/Taipei', 'not/a-timezone', '台北',
];
save(
  'time-zone',
  zoneNames.map((tz, i) => {
    const ms = Date.parse(instants[i % instants.length]) - (i % 3);
    // 空字串在計算日期時代表台北，在檢查設定時無效。
    return { tz, ms, valid: time.isValidIanaTimezone(tz), parts: attempt(() => time.partsInTz(tz, ms)) };
  }),
);

const calendar = await lib('calendarDates');
const day = (n) => new Date(Date.UTC(1999, 11, 28) + n * 86400000).toISOString().slice(0, 10);
const oddDates = [
  '', 'bad', '2026-02-30', '2026-13-01', '2026-00-10', '2026-04-31', '2026/04/29', '04-29-2026', '2026-4-29', '20260429',
  ' 2026-04-29', '2026-04-29 ', '2026-04-29\n', '２０２６-04-29', '0000-01-01', '0000-01-08', '0050-06-15', '0099-12-31', '0100-01-01',
  '1900-02-29', '2000-02-29', '2100-02-29', '9999-11-30', '9999-12-01', '9999-12-31',
];
save(
  'calendar',
  [...oddDates.flatMap((d) => [d, d, d, d]), ...series(2400, (i) => day(i * 7 + (i % 5)))].map((date, i) => {
    const view = ['month', 'week'][i % 2];
    const direction = i % 4 < 2 ? 1 : -1;
    const days = [0, 1, -1, 31, -366, 4000000][i % 6];
    const range = calendar.getCalendarRange(date, view);
    return {
      date, view, direction, days,
      out: {
        valid: calendar.isCalendarIsoDate(date),
        strict: time.isValidIsoDate(date),
        add: calendar.addCalendarDays(date, days),
        range,
        dates: range ? calendar.listCalendarDates(range) : [],
        shift: calendar.shiftCalendarAnchor(date, view, direction),
      },
    };
  }),
);

const isoStrings = [
  '', 'not-a-date', '2026-04-29T07:30:00+08:00', '2026-04-29T07:30:00-0700', '2026-13-01',
  '2026-04-29T25:00:00Z', '2026-04-29', '2026-04', '2026', '2026-04-29T07:30Z', '2026-04-29T07:30:00', '2026-04-29 07:30:00',
];
save(
  'iso-time',
  [
    ...isoStrings,
    ...series(2000, (i) => {
      const iso = new Date(Date.UTC(2020, 0, 1) + i * 123456789).toISOString();
      const fraction = ['', '.1', '.12', '.123', '.123456', '.999999'][i % 6];
      const base = iso.slice(0, 19) + fraction;
      return [base + 'Z', base, base.replace('T', ' ')][i % 3];
    }),
  ].map((value) => ({ in: value, out: attempt(() => time.toIsoUtc(value)) })),
);

// 三個字母的代碼全部列舉，另加格式錯誤與大小寫轉換的特例。
const money = await lib('moneyDecimal');
const { ISO_4217_CODES, isValidCurrency } = await lib('iso4217');
const { DEFAULT_EXCHANGE_RATES } = await lib('exchangeRateDefaults');
const letters = [...'ABCDEFGHIJKLMNOPQRSTUVWXYZ'];
const amounts = [0, 1234, -1234, 1234567, 5, -5, 999.5, 0.5, -0.4, 1e15, 100005, 1e21];
const codes = [
  ...cross(letters, letters, letters).map((p) => p.join('')),
  ...ISO_4217_CODES.flatMap((code) => [code, code.toLowerCase()]),
  '', 'US', 'USDX', 'U1D', ' USD', 'USD ', 'ＵＳＤ', 'ßa', '\ufb06n', 'ıls', 'twd', 'jpY',
];
save(
  'currency',
  codes.map((code, i) => {
    const amount = amounts[i % amounts.length];
    return {
      code, amount,
      valid: isValidCurrency(code),
      unit: money.getSmallestUnit(code),
      display: money.formatForDisplay(amount, code),
      rate: DEFAULT_EXCHANGE_RATES[code] ?? null,
    };
  }),
);

// 金額以字串保存，-0 和 Infinity 才不會在 JSON 裡遺失。
const ledger = await lib('formatLedgerAmount');
const values = [
  '0', '-0', '1.005', '0.125', '0.375', '2.675', '1.115', '0.5', '1.5', '2.5', '-0.4', '-0.004', '999.995', '999999.5', '1e21', '-1e21',
  '1.7976931348623157e308', '5e-324', '1e-7', 'NaN', 'Infinity', '-Infinity', '', 'abc', ' 12 ', '9007199254740993',
  ...series(400, (i) => String(((i * 7919 - 1500000) * 1.37) / [1, 10, 100, 1000][i % 4])),
];
save(
  'ledger-amount',
  cross(values, ['TWD', ' usd ', 'JPY', '', 'ß'], [true, false]).map(([value, currency, incoming]) => ({
    value, currency, incoming,
    amount: ledger.formatLedgerAmount(value, 'zh-TW', currency),
    entry: ledger.formatLedgerEntry({ amount: value, originalAmount: value, currency, incoming, locale: 'zh-TW' }),
  })),
);

const { getConfiguredAppOrigin } = await lib('appOrigin');
const { resolvePasskeyExpectedOrigin, isTrustedBrowserOrigin } = await lib('originPolicy');
const appUrls = [
  '', ' ', 'https://asset.example.com', ' https://Asset.Example.com/ ', 'HTTPS://ASSET.EXAMPLE.COM', 'https://asset.example.com:443', 'https://asset.example.com:0443/',
  'https://asset.example.com:8443/', 'https://asset.example.com:99999', 'https://asset.example.com:', 'https://asset.example.com/app', 'https://asset.example.com//',
  'https://asset.example.com/.', 'https://asset.example.com/x/..', 'https://asset.example.com/?', 'https://asset.example.com/#', 'https://asset.example.com?x=1',
  'https://asset.example.com/#top', 'https://user@asset.example.com', 'https://user:pw@asset.example.com', 'https://:pw@asset.example.com', 'https://@asset.example.com',
  'https:asset.example.com', 'https:/asset.example.com', 'https:\\\\asset.example.com\\', 'https://', 'https:///', 'asset.example.com', '//asset.example.com',
  'ftp://asset.example.com', 'https://a b.com', 'https://asset.example.com\t/', 'http://asset.example.com', 'http://localhost', 'http://LOCALHOST:3000/', 'http://localhost:80',
  'http://127.0.0.1:3000', 'http://[::1]:3000', 'http://[0:0:0:0:0:0:0:1]:3000', 'http://[::2]', 'https://[2001:DB8::1]/', 'http://localhost.evil.example', 'http://user@localhost', 'javascript:alert(1)',
];
const allowLists = ['', ' , ', 'https://asset.example.com', ' https://a.example , https://asset.example.com ', 'https://asset.example.com/'];
const requests = ['', 'https://asset.example.com', ' https://asset.example.com ', 'https://a.example', 'https://evil.example', 'null', 'http://localhost:3000'];
save(
  'origin',
  cross(appUrls, allowLists, ['production', 'development', 'test'], requests).map(([app, allowed, node, request]) => {
    setEnv({ APP_URL: app, ALLOWED_ORIGINS: allowed, NODE_ENV: node });
    return {
      app, allowed, node, request,
      origin: getConfiguredAppOrigin(),
      passkey: resolvePasskeyExpectedOrigin(request),
      trusted: isTrustedBrowserOrigin(request.trim() ? new Headers({ origin: request }) : new Headers()),
    };
  }),
);

const { nodeRunsJob } = await lib('goJobs');
const jobs = ['recurring', 'invoice-match', 'stock-recurring', 'stock-price', 'webhook', 'push', 'audit-prune', 'reports', 'restic', 'keyring'];
const lists = [
  '', ' , ', 'all', 'unknown', 'stock', 'PUSH', 'push;webhook', 'push webhook', '\ufeffpush\u3000', '\u0085push', jobs.join(', '),
  ...series(200, (i) => jobs.filter((_, j) => ((i * 37 + 5) >> j) & 1).join([',', ' ,', ',,'][i % 3])),
];
save(
  'go-jobs',
  cross(lists, jobs).map(([value, job]) => {
    setEnv({ ASSETPILOT_GO_JOBS: value });
    return { value, job, go: !nodeRunsJob(job) };
  }),
);

const { getSentryBrowserConfig } = await lib('sentryRuntimeConfig');
const dsns = [
  '', '  ', 'https://public@o1.ingest.sentry.io/1', ' https://public:old-secret@O1.Ingest.Sentry.io/1 ', 'https://public@sentry.example.com:443/7',
  'http://public@sentry.example.com:8080/prefix/7', 'https://public@sentry.example.com', 'not-a-dsn', 'sentry.example.com/1',
];
const rates = ['', ' ', '0', '0.25', '2', '-1', 'abc', '1e-3', '0x1', 'Infinity', '-Infinity', ' 0.5 ', '1,0', ...series(60, (i) => String(i / 59))];
save(
  'sentry-config',
  cross(dsns, rates, ['', 'staging'], ['', 'production']).map(([dsn, rate, environment, node]) => {
    setEnv({ SENTRY_DSN: dsn, SENTRY_TRACES_SAMPLE_RATE: rate, SENTRY_ENVIRONMENT: environment, NODE_ENV: node });
    return { dsn, rate, environment, node, out: getSentryBrowserConfig() };
  }),
);

const { scrubSentryEvent, scrubSentrySpan } = await lib('sentryPrivacy');
const urls = ['', '/login', '/login#reset', '/reports?month=2026-12', 'https://asset.example/t?q=薪水#top', 'https://asset.example/t#a?b'];
const names = [
  'http.query', 'HTTP.Fragment', 'url.query', 'url.fragment', 'url.full', 'URL', 'graphql.query_string', 'query_string', 'querystring', 'user.id',
  'username', 'browser.web_vital.inp.target', 'css.selector', 'element', 'domain', 'http.method', 'note', 'status_code',
];
const contents = [...urls, 'button[aria-label="編輯 餐飲"]', 'a title=x', 200, true, null];
const categories = ['', 'console', 'ui.click', 'ui', 'http', 'navigation'];
const headers = { Authorization: 'x', COOKIE: 'x', 'set-cookie': 'x', 'X-Api-Key': 'x', 'x-auth-token': 'x', 'Content-Type': 'application/json', Accept: '*/*' };
save(
  'sentry-scrub',
  series(2400, (i) => {
    const data = () => Object.fromEntries([0, 5, 11].map((n) => [names[(i + n) % names.length], contents[(i + n * 3) % contents.length]]));
    const input = {
      url: urls[i % urls.length],
      headers: Object.fromEntries(Object.entries(headers).filter((_, j) => (i >> j) & 1)),
      breadcrumbs: [0, 1, 2].map((n) => ({ category: categories[(i + n) % categories.length], data: data() })),
      span: { name: urls[(i + 1) % urls.length], op: ['', 'http.server'][i % 2], description: ['GET /t', 'button[aria-label="餐飲"]', 'x title=y'][i % 3], data: data() },
    };
    const copy = structuredClone(input);
    const event = scrubSentryEvent({
      user: { id: 'u1' }, breadcrumbs: copy.breadcrumbs,
      request: { url: copy.url, headers: copy.headers, cookies: 'a=b', data: 'x', query_string: 'q=1', fragment: 'x' },
    });
    // Node 以 undefined 表示沒有操作名稱，Go 的欄位是空字串。
    const span = scrubSentrySpan({ ...copy.span, op: copy.span.op || undefined });
    return { in: input, out: { user: event.user ?? null, request: event.request, breadcrumbs: event.breadcrumbs, span: { ...span, op: span.op ?? '' } } };
  }),
);
