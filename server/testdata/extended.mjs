// Run only pure exports of the same TypeScript modules used by the web server.
// Some import db.ts, so isolate its module initialization from all real settings.
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { generateVAPIDKeys } from 'web-push';
import { csvBoundaryCases, decodeStatement } from './csv-cases.mjs';
import { ofxBoundaryCases } from './ofx-cases.mjs';
import { pacific, pacificInstants } from './check-user-time.mjs';
import { invoiceInputs, repaymentInputs, invalidDebtInputs } from './check-allocations.mjs';
import { tradeInputs } from './check-fees-tax.mjs';
import { reportInputs } from './check-reports.mjs';
import { collateInputs } from './check-collate.mjs';
import { auditCases, ledgerCases } from './check-audit.mjs';

const [repo, out] = process.argv.slice(2);
const vapid = generateVAPIDKeys();
const origin = 'https://asset.example.com';
Object.assign(process.env, {
  ENV_PATH: path.join(out, 'unused-' + crypto.randomUUID()),
  JWT_SECRET: 'synthetic-only',
  API_TOKEN_ENCRYPTION_KEY: Buffer.alloc(32, 3).toString('hex'),
  VAPID_PUBLIC_KEY: vapid.publicKey,
  VAPID_PRIVATE_KEY: vapid.privateKey,
  ALLOWED_ORIGINS: origin,
});
delete process.env.DATABASE_URL;
delete process.env.DIRECT_URL;
const lib = (name) => import(pathToFileURL(path.join(repo, 'lib', name + '.ts')).href);
const save = (name, rows) => {
  assert(rows.length >= 2000, name);
  fs.writeFileSync(path.join(out, name + '.json'), JSON.stringify(rows));
  console.log(name, rows.length);
};
const cases = (fn) => Array.from({ length: 2000 }, (_, i) => fn(i));
const cycle = (arr, i) => arr[i % arr.length];
const amount = (i) => [0, -1, 0.5, 1, 1e9, 0.000001, ''][i] ?? (i * 7919) % 1000000;
const dates = ['2024-02-28', '2024-02-29', '2024-03-01', '2024-03-02'];
const fees = await lib('stockHelpers');
function tradeCase(input) {
  const { shares, price, settings, market, type, dayTrade, date } = input;
  return {
    ...input,
    out: {
      fee: fees.calcStockFeeForTrade(shares, price, settings, market),
      tax: fees.calcStockTaxForTrade(shares, price, type, settings, market, dayTrade, date),
    },
  };
}
save(
  'fees-tax',
  cases((i) => {
    const shares = [0, -1, 1, 999, 1000, 1001, 0.5][i] ?? (i * 37) % 12501;
    const price = i < 7 ? '0.50' : String(amount(i) / 100);
    const settings = {
      ...fees.DEFAULT_STOCK_SETTINGS,
      feeDiscount: cycle([1, 0.28, 0.6, 0], Math.floor(i / 5)),
    };
    const type = cycle(['stock', 'etf', 'warrant'], i);
    const market = i % 11 ? 'TW' : 'US';
    const dayTrade = i % 2 === 0;
    const date = cycle(
      ['2017-04-27', '2017-04-28', '2026-12-22', '2027-12-31', '2028-01-01', ''],
      Math.floor(i / 7),
    );
    return tradeCase({ shares, price, settings, type, market, dayTrade, date });
  }).concat(tradeInputs.map(tradeCase)),
);
const { buildPerformanceReport, valuePortfolioAt, addDays, daysBetween } = await lib('portfolioPerformance');
function performanceCase(input) {
  const { trend, summary, twr, xirr, missingPrices, fx } = buildPerformanceReport(input);
  const daily = Array.from({ length: daysBetween(input.from, input.to) + 1 }, (_, i) =>
    valuePortfolioAt(input.transactions, input.prices, addDays(input.from, i)),
  );
  const out = { daily, trend, summary, twr, xirr, missingPrices };
  if (input.fx) out.fx = fx;
  return { input, out };
}

const openingLot = { shares: 10, price: 100, fee: 20 };
const singleShare = { shares: 1, price: 1, fee: 0 };
const usdToTwd = {
  baseCurrency: 'TWD',
  baseRateToTwd: '1',
  baseSource: 'identity',
  baseFetchedAt: null,
  nativeRateToTwd: '32',
  nativeSource: 'manual',
  nativeFetchedAt: null,
};

function annual(scenario, options = {}) {
  const { year = 2024, close = 110, gap = 0, lot = openingLot, sale, realizedPl = 0, fx } = options;
  const from = year + '-01-01';
  const to = year + '-12-31';
  const opening = addDays(from, -1);
  const lastQuote = addDays(to, -gap);
  const saleDate = year + '-06-03';
  const transactions = [{ stockId: 's', type: 'buy', date: opening, ...lot }];
  if (sale) transactions.push({ stockId: 's', type: 'sell', date: saleDate, ...sale });

  // Weekly quotes keep the valuation available until the intentional year-end gap.
  const quotes = new Set([lastQuote]);
  for (let day = opening; day < lastQuote; day = addDays(day, 7)) quotes.add(day);
  if (sale) quotes.add(saleDate);
  const prices = [...quotes].sort().map((date) => ({
    date,
    close: sale && date >= saleDate ? sale.price : date === lastQuote ? close : lot.price,
  }));
  const currency = fx ? 'USD' : 'TWD';
  const input = {
    from,
    to,
    market: fx ? 'US' : 'TW',
    currency,
    stocks: [{ id: 's', symbol: fx ? 'AAPL' : '2330', currency }],
    transactions,
    dividends: [],
    prices: { s: prices },
    realizedPl,
    fx,
  };
  return { scenario, ...performanceCase(input) };
}
save(
  'performance',
  cases((i) => {
    const shares = (i % 200) + 1;
    const input = {
      from: dates[0],
      to: dates.at(-1),
      market: 'TW',
      currency: 'TWD',
      stocks: [{ id: 's', symbol: '2330', currency: 'TWD' }],
      transactions:
        i % 23 ? [{ stockId: 's', type: 'buy', date: dates[0], shares, price: '100', fee: i % 20 }] : [],
      dividends: i % 3 ? [] : [{ stockId: 's', date: dates[2], cashDividend: i % 17 }],
      prices: {
        s:
          i % 29 === 0
            ? []
            : dates.map((date, d) => ({ date, close: (100 + (((i * d) % 61) - 30) / 100).toFixed(2) })),
      },
      realizedPl: 0,
    };
    return performanceCase(input);
  }).concat(
    annual('common-year', { year: 2023 }),
    annual('leap-year'),
    annual('loss', { close: 50 }),
    annual('flat', { close: 100 }),
    annual('partial-sale', { sale: { shares: 5, price: 120, fee: 10, tax: 5 }, realizedPl: 75 }),
    annual('liquidation', { sale: { shares: 10, price: 120, fee: 10, tax: 5 }, realizedPl: 165 }),
    annual('zero-proceeds', { lot: singleShare, sale: { shares: 1, price: 1, fee: 1, tax: 0 }, realizedPl: -1 }),
    annual('negative-proceeds', { lot: singleShare, sale: { shares: 1, price: 1, fee: 20, tax: 0 }, realizedPl: -20 }),
    annual('quote-7-days', { gap: 7 }),
    annual('quote-8-days', { gap: 8 }),
    annual('usd-to-twd', { fx: usdToTwd }),
    annual('missing-fx', { fx: { ...usdToTwd, nativeRateToTwd: null, nativeSource: null } }),
  ),
);
const { allocateRepayment } = await lib('creditCardRepaymentAllocation');
save(
  'repayment',
  cases((i) => {
    const cards = Array.from({ length: (i % 7) + 1 }, (_, j) => ({
      id: 'c' + j,
      debt: ((i * (j + 1) * 331) % 100000) + 1,
    }));
    const paid = i < 4 ? [0, -1, 1, 1.5][i] : cards.length + i * 23;
    if (i === 4) cards.length = 0;
    if (i < 5) {
      assert.throws(() => allocateRepayment(paid, cards));
      return { paid, cards, error: true };
    }
    return { paid, cards, out: allocateRepayment(paid, cards) };
  }).concat(
    repaymentInputs.map((input) => ({ ...input, out: allocateRepayment(input.paid, input.cards) })),
    invalidDebtInputs.map((input) => {
      assert.throws(() => allocateRepayment(input.paid, input.cards), /debt/);
      return { ...input, error: true };
    }),
  ),
);
const { allocateInvoiceAmounts } = await lib('invoiceCore');
save(
  'invoice-allocation',
  cases((i) => {
    const items = Array.from({ length: (i % 6) + 1 }, (_, j) => ({
      subtotal: String(((i + j) % 199) + 1),
      adjustedSubtotal: String(i % 11 ? ((i + j) % 17) + 0.5 : 0),
    }));
    const paid = i % 101,
      total = i % 9 ? items.reduce((n, x) => n + Number(x.subtotal), 0) : 1e8;
    const discount = String(i % 3);
    return { items, paid, total, discount, out: allocateInvoiceAmounts(items, paid, total, discount) };
  }).concat(invoiceInputs.map((input) => ({
    ...input,
    out: allocateInvoiceAmounts(input.items, input.paid, input.total, input.discount),
  }))),
);
const { computeGoalProgress } = await lib('savingsGoal');
save(
  'savings-goal',
  cases((i) => {
    const input = {
      startDate: '2024-02-28',
      targetDate: '2024-03-02',
      today: cycle(['2024-02-27', ...dates, '2024-03-03'], i),
      targetAmount: 100000 + i * 25,
      contributedAmount: amount(i),
    };
    return { input, out: computeGoalProgress(input) };
  }).concat(reportInputs['savings-goal'].map(({ scenario, input }) => ({
    scenario, input, out: computeGoalProgress(input),
  }))),
);
const { buildHeatmap } = await lib('reportHeatmap');
save(
  'heatmap',
  cases((i) => {
    const daily = Object.fromEntries(dates.map((d, k) => [d, amount(i + k)]));
    const from = dates[0],
      to = dates.at(-1);
    return { daily, from, to, out: buildHeatmap(daily, from, to) };
  }).concat(reportInputs.heatmap.map(({ scenario, daily, from, to }) => ({
    scenario, daily, from, to, out: buildHeatmap(daily, from, to),
  }))),
);
const { buildCategoryAggregateNodes } = await lib('dashboardHelpers');
save(
  'dashboard',
  cases((i) => {
    const rows = Array.from({ length: (i % 6) + 1 }, (_, j) => ({
      category_id: j ? 'c' + j : null,
      cat_name: j ? '項目' + j : null,
      cat_parent_id: j % 2 ? 'food' : null,
      cat_parent_name: '餐飲',
      amount: amount(i + j),
    }));
    return { rows, out: buildCategoryAggregateNodes(rows) };
  }).concat(reportInputs.dashboard.map(({ scenario, rows }) => ({
    scenario, rows, out: buildCategoryAggregateNodes(rows),
  }))),
);

const { parseReconciliationCsv } = await lib('csvReconciliationParser');
const { parseOfx } = await lib('ofxParser');
const parsed = (fn) => {
  try {
    return { out: fn() };
  } catch (err) {
    if (!['OfxParseError', 'ReconciliationCsvError'].includes(err.constructor.name)) throw err;
    return { error: err.message };
  }
};
function csvReference({ scenario, encoding, bytes, profile }) {
  const text = decodeStatement({ encoding, bytes });
  return {
    scenario,
    encoding,
    bytes: bytes.toString('base64'),
    profile,
    ...parsed(() => parseReconciliationCsv(text, profile)),
  };
}
save(
  'csv',
  cases((i) => {
    const delimiter = cycle([',', ';', '\t'], i);
    const profile = {
      delimiter,
      amountSign: i % 2 ? 'signed' : 'credit_card',
      columns: { date: 'date', amount: 'amount', description: 'memo' },
    };
    const encoding = i % 5 === 0 ? 'big5' : 'utf-8';
    const date = cycle(['2024-02-29', '2024/03/01', '20240230', 'bad'], Math.floor(i / 3));
    const prefix = encoding === 'utf-8' && i % 2 ? '\uFEFF' : '';
    const head =
      prefix +
      ['date', 'amount', 'memo'].join(delimiter) +
      '\r\n' +
      [date, String(amount(i)), ''].join(delimiter);
    const bytes =
      encoding === 'big5'
        ? Buffer.concat([Buffer.from(head), Buffer.from('a4a4a4e5', 'hex')])
        : Buffer.from(head + cycle(['=1+1', '"旅遊,餐飲"', '@test', '中文'], i));
    return csvReference({ encoding, bytes, profile });
  }).concat(csvBoundaryCases().map(csvReference)),
);
save(
  'ofx',
  cases((i) => {
    const xml = i % 2 === 0;
    const field = (k, v) => '<' + k + '>' + v + (xml ? '</' + k + '>' : '');
    const date = cycle(['20240229', '20240301120000', 'bad', '20260230'], Math.floor(i / 2));
    const content =
      i % 13 === 0
        ? 'broken ' + i
        : '<OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS>' +
          field('CURDEF', 'TWD') +
          '<BANKTRANLIST><STMTTRN>' +
          field('TRNTYPE', 'DEBIT') +
          field('DTPOSTED', date) +
          field('TRNAMT', -Number(amount(i))) +
          field('FITID', 'row-' + i) +
          field('NAME', '旅遊') +
          '</STMTTRN></BANKTRANLIST></STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>';
    return { content, ...parsed(() => parseOfx(content)) };
  }).concat(ofxBoundaryCases().map((input) => ({ ...input, ...parsed(() => parseOfx(input.content)) }))),
);
const time = await lib('userTime');
const zones = [
  'Asia/Taipei',
  'America/New_York',
  'Australia/Sydney',
  'Europe/London',
  'UTC',
  'Asia/Kathmandu',
  'Pacific/Kiritimati',
];
const times = [
  '2026-12-22T04:00:00Z',
  '2024-02-29T16:00:00Z',
  '2026-03-08T07:00:00Z',
  '2026-11-01T06:00:00Z',
  '2026-12-31T23:59:59Z',
];
function calendarCase(zone, ms) {
  time.__setNowMs(ms);
  return {
    zone, ms,
    out: {
      today: time.todayInUserTz(zone),
      month: time.monthInUserTz(zone),
      parts: time.partsInTz(zone),
    },
  };
}
try {
  const original = cases((i) => {
    const ms = Date.parse(cycle(times, Math.floor(i / zones.length))) +
      (Math.floor(i / (zones.length * times.length)) - 1) * 60000;
    return calendarCase(cycle(zones, i), ms);
  });
  save('user-time', original.concat(pacificInstants.map((ms) => calendarCase(pacific, ms))));
} finally {
  time.__setNowMs(null);
}
const names = [
  '一',
  '中',
  '阿',
  '台',
  '臺',
  '蘋果',
  '銀行',
  '餐飲',
  '１２',
  '12',
  'A',
  'a',
  'é',
  'e\u0301',
  '🙂',
  '',
];
const { suggestCategories } = await lib('smartCategorySuggestions');
function collate(locale, input) {
  return { locale, input, out: input.toSorted((a, b) => a.localeCompare(b, locale)) };
}
save('collate', [
  ...cases((i) => {
    const locale = cycle(['zh-Hant', 'zh-TW', 'zh-Hans', 'en-US'], i);
    return collate(locale, names.map((name, j) => name + ((i * (j + 5)) % 997)));
  }),
  ...collateInputs().map(({ scenario, locale, input, request }) => ({
    scenario,
    ...collate(locale, input),
    suggestion: { request, ids: suggestCategories(request).map((row) => row.categoryId) },
  })),
]);

// These synthetic keys exist only for testing Node ↔ Go interoperability.
// Repeated runs compare the decrypted output, never the randomized nonce.
const { wrapPurposeKey, unwrapPurposeKey, KEYRING_PURPOSES } = await lib('keyringCore');
const { encryptWithDek, decryptWithDek, wrapDek, unwrapDek } = await lib('photoCryptoCore');
const { withNewBackupArchive, decryptBackupArchive } = await lib('backupArchive');
const { isValidBackupPassphrase } = await lib('backupPassphrase');
const sample = (i) =>
  crypto
    .createHash('sha256')
    .update('fixture-' + i)
    .digest();
const root = sample('root');
const phrase = 'synthetic-backup-roundtrip-only';
const cryptoCases = await withNewBackupArchive(phrase, (archive) =>
  cases((i) => {
    const key = sample(i);
    const text = '測試 ' + i + ' ' + cycle(['', '\u0000', '𝄞', 'é', 'a'.repeat(512)], i);
    const plain = Buffer.from(text);
    switch (i % 4) {
      case 0: {
        const purpose = cycle(KEYRING_PURPOSES, i),
          kid = 'k_fixture_' + i;
        const record = wrapPurposeKey(key, root, purpose, kid);
        const out = unwrapPurposeKey(record, root, purpose, kid);
        assert.deepEqual(out, key);
        assert.throws(() => unwrapPurposeKey(record, root, purpose, kid + '_wrong'));
        return { kind: 'keyring', i, purpose, kid, record, out: out.toString('base64') };
      }
      case 1: {
        const dek = wrapDek(root, key);
        const file = encryptWithDek(key, plain);
        const decoded = unwrapDek(root, dek.wrapped, dek.iv, dek.tag);
        const out = decryptWithDek(decoded, file);
        assert.deepEqual(out, plain);
        return { kind: 'photo', i, dek, file: file.toString('base64'), out: out.toString('base64') };
      }
      case 2: {
        const file = archive.encrypt(text);
        const out = archive.decrypt(file);
        assert.equal(out, text);
        return { kind: 'backup', i, file: file.toString('base64'), out };
      }
      default: {
        const value = cycle(['x', '字', '🙂', ' ', '\n'], i).repeat(Math.floor(i / 4));
        return { kind: 'passphrase', i, value, out: isValidBackupPassphrase(value) };
      }
    }
  }),
);
const archiveFile = Buffer.from(cryptoCases[2].file, 'base64');
assert.equal(await decryptBackupArchive(archiveFile, phrase), cryptoCases[2].out);
await assert.rejects(decryptBackupArchive(archiveFile, phrase + '-other'), {
  code: 'decryption_failed',
});
save('crypto', cryptoCases);

const { verifyPasskeyRegistration } = await lib('passkeyRegistration');
const keys = [
  [-7, crypto.generateKeyPairSync('ec', { namedCurve: 'P-256' }).publicKey],
  [-257, crypto.generateKeyPairSync('rsa', { modulusLength: 2048 }).publicKey],
  [-8, crypto.generateKeyPairSync('ed25519').publicKey],
].map(([algorithm, key]) => [
  algorithm,
  key.export({ type: 'spki', format: 'der' }).toString('base64url'),
]);
const modes = ['valid', 'no-uv', 'rp', 'origin', 'cross', 'type', 'challenge', 'algorithm', 'synced'];
const registrations = [];
for (let i = 0; i < 2000; i++) {
  const [algorithm, publicKey] = cycle(keys, i);
  const mode = cycle(modes, Math.floor(i / keys.length));
  const id = sample(i).toString('base64url'),
    challenge = 'challenge-' + i;
  const client = {
    type: mode === 'type' ? 'webauthn.get' : 'webauthn.create',
    origin: mode === 'origin' ? 'https://other.example.com' : origin,
    challenge: mode === 'challenge' ? 'other' : challenge,
    crossOrigin: mode === 'cross',
  };
  const auth = Buffer.alloc(55 + 32);
  crypto
    .createHash('sha256')
    .update(mode === 'rp' ? 'other.example.com' : 'asset.example.com')
    .digest()
    .copy(auth);
  auth[32] = mode === 'no-uv' ? 65 : mode === 'synced' ? 93 : 69;
  auth.writeUInt32BE(i, 33);
  auth.writeUInt16BE(32, 53);
  sample(i).copy(auth, 55);
  const registration = {
    id,
    response: {
      clientDataJSON: Buffer.from(JSON.stringify(client)).toString('base64url'),
      authenticatorData: auth.toString('base64url'),
      publicKey,
      publicKeyAlgorithm: mode === 'algorithm' ? 0 : algorithm,
      transports: ['internal'],
    },
  };
  let out = null;
  try {
    const credential = await verifyPasskeyRegistration(registration, challenge, origin);
    assert.equal(credential.publicKey, publicKey);
    out = { id: credential.id, algorithm: credential.algorithm, transports: credential.transports };
  } catch (err) {
    if (err instanceof assert.AssertionError) throw err;
  }
  assert.equal(Boolean(out), mode === 'valid' || mode === 'synced', mode);
  registrations.push({ id, mode, challenge, algorithm, registration, out });
}
save('passkey-register', registrations);

save('ledger', await ledgerCases(lib));
save('audit', await auditCases(lib));
