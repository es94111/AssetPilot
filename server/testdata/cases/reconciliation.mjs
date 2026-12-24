// 對帳的配對規則與欄位設定。
import { attempt, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const { matchReconciliation } = await lib('reconciliationMatch');
const { parseReconciliationCsv } = await lib('csvReconciliationParser');
const { parseProfileConfig } = await lib('reconciliationStore');

const hex = () => series(32, () => pick([...'0123456789abcdef'])).join('');
const day = (n) => new Date(Date.UTC(2026, 1, 25 + n)).toISOString().slice(0, 10); // 跨過 2 月底
const ledger = (date, amount, more = {}) => ({ id: hex(), date, amount, direction: 'debit', description: '帳本', fitid: '', ...more });
const statement = (line, date, amount, more = {}) => ({ line, date, amount, direction: 'debit', description: '對帳單', fitid: '', ...more });
const shuffle = (list) => {
  for (let i = list.length - 1; i > 0; i--) {
    const j = int(0, i);
    [list[i], list[j]] = [list[j], list[i]];
  }
  return list;
};

const named = [];
const add = (scenario, l, s, windowDays) => named.push({ scenario, ledger: l, statement: s, windowDays });
for (const windowDays of [0, 0.5, 1, 3, 3.5, 7]) {
  for (const gap of [0, 1, 2, 3, 4, 7, 8]) {
    add(`相差 ${gap} 天`, [ledger(day(0), 100)], [statement(2, day(gap), 100)], windowDays);
    add(`早 ${gap} 天`, [ledger(day(gap), 100)], [statement(2, day(0), 100)], windowDays);
  }
}
for (const gap of [0, 0.001, 0.0099999, 0.00999999999, 0.01, 0.0100001, 0.02, 0.1]) {
  for (const base of [0, 0.1, 100, 1250, 99999.99]) add(`金額差 ${gap}`, [ledger(day(0), base + gap)], [statement(2, day(0), base)], 3);
}
for (const [n, m] of [[1, 3], [3, 1], [3, 3], [5, 2]]) {
  add('同日多筆同額', series(n, () => ledger(day(0), 100)), series(m, (i) => statement(i + 2, day(0), 100)), 3);
  add('不同日多筆同額', series(n, (i) => ledger(day(i), 100)), series(m, (i) => statement(9 - i, day(i + 1), 100)), 3);
}
add('同日最接近金額同分', [ledger(day(0), 90), ledger(day(0), 110), ledger(day(0), 110), ledger(day(0), 90)], [statement(2, day(0), 100), statement(3, day(0), 100)], 3);
add('識別碼相同取最早', [ledger(day(9), 1, { fitid: 'F' }), ledger(day(1), 2, { fitid: 'F' })], [statement(3, day(0), 2, { fitid: 'F' }), statement(2, day(0), 1, { fitid: 'F' }), statement(4, day(0), 1, { fitid: 'F' })], 0);
add('識別碼相同方向不同', [ledger(day(0), 5, { fitid: 'F' })], [statement(2, day(30), 5, { fitid: 'F', direction: 'credit' })], 0);
for (const date of ['', '2026-2-25', '2026/02/25', '2026-02-31', '2026-13-01', '0026-02-25', '2026-02-25T00:00', '2026-02-25\n', 'abc']) {
  add('帳本日期看不懂', [ledger(date, 100), ledger(day(1), 7)], [statement(2, day(0), 100), statement(3, day(3), 90)], 5);
}
add('沒有資料', [], [], 3);

const amounts = [100, 100, 100, 100.004, 100.01, 100.02, 99.99, 50, 0, 0.1, 0.30000000000000004, 1.005, 12345.67];
const random = () => {
  const line = shuffle(series(12, (i) => i + 2));
  const direction = () => pick(['debit', 'debit', 'credit']);
  const fitid = () => (rnd() < 0.2 ? pick(['F1', 'F2', 'F3']) : '');
  const spread = pick([0, 2, 6]);
  return {
    scenario: '隨機', windowDays: pick([0, 1, 3, 3, 3, 10]),
    ledger: series(int(0, 10), () => ledger(day(int(0, spread)), pick(amounts), { direction: direction(), fitid: fitid(), description: pick(['', '午餐', 'a']) })),
    statement: series(int(0, 10), (i) => statement(line[i], day(int(0, spread)), pick(amounts), { direction: direction(), fitid: fitid(), description: pick(['', '刷卡']) })),
  };
};
save('reconciliation-match', [...named, ...series(3000, random)].map((c) => ({
  ...c, out: matchReconciliation(c.ledger, c.statement, { dateWindowDays: c.windowDays }),
})));

// 欄位設定的原文、存進資料庫的文字，以及用這份設定解析檔案的結果。
const headers = ['日期', '金額', '摘要', '支出', '收入', '1'];
const csv = [headers.join(','), '2026-09-01,-5,午餐,5,,x', '2026/09/02,7,"a;b",,7,y', '02/09/2026,(3),z,,,'].join('\n');
const text = (v) => JSON.stringify(v);
const value = () => pick([() => text(pick(headers)), () => text(pick(headers)), () => pick(['""', 'null', 'false', '0', '"沒有"', '77', '["甲",7]', '{}', '"\\u65e5\\u671f"', '"\\ud83d\\ude00/\\/<&\\u2028\\u0001\\b\\f"'])])();
const member = (name, v) => pick(['', ' ', '\n']) + text(name) + pick([':', ' : ']) + v;
const columns = () => pick([
  () => '{' + shuffle(['date', 'amount', 'description', ...pick([[], [], ['debit', 'credit'], ['fitid', 'account', '2', '10', '01'], ['date']])]).map((name) => member(name, name === 'date' && rnd() < 0.8 ? '"日期"' : name === 'amount' && rnd() < 0.7 ? '"金額"' : value())).join(',') + '}',
  () => '{"date":"日期","amount":"金額","description":"摘要"}', () => '{"date":"日期","debit":"支出","credit":"收入"}',
  () => pick(['null', '[]', '["日期"]', '"日期"', '1', '{}', 'true']),
])();
const others = {
  delimiter: ['","', '";"', '""', 'null', '",,"', '1', '"\\t"'], hasHeader: ['true', 'false', 'null', '0', '"false"'],
  skipRows: ['0', '1', '2', '3', '4', '99', '-1', '"1"', '"x"', 'null', 'true', '1e400', '-0', '[1]'],
  dateFormat: ['"auto"', '"YYYY/MM/DD"', '"DD/MM/YYYY"', '"MM/DD/YYYY"', '"不認得"', 'null', '""'], amountSign: ['"signed"', '"credit_card"', 'null', '"x"'],
  備註: ['1.50', '1E3', '1e-7', '1e21', '-0', '[1, 2 ,{"b":1,"a":[]}]', 'true'], 3: ['1'], 0: ['2'],
};
const profile = () => {
  const list = Object.keys(others).filter(() => rnd() < 0.25).map((name) => member(name, pick(others[name])));
  if (rnd() < 0.95) list.push(member('columns', columns()));
  if (rnd() < 0.05) list.push(member('columns', columns())); // 重複欄位取最後一個，位置照第一個
  return '{' + shuffle(list).join(',') + '}';
};
const broken = ['', '{}', 'null', '1', '"abc"', '[]', '[{"columns":{}}]', '{"columns"', '{"columns":{}} x', ' {"columns":{}} ', '{"columns":{"a":1,}}', "{'columns':{}}"];
save('reconciliation-profile', series(4000, (i) => {
  const source = broken[i] ?? profile();
  const parsed = attempt(() => JSON.parse(source));
  const result = parsed.error || !parsed.out ? {} : attempt(() => {
    const { rows, errors, headers: titles } = parseReconciliationCsv(csv, parsed.out);
    return { rows, errors, headers: titles };
  });
  return { source, stored: parsed.error ? '' : JSON.stringify(parsed.out), config: parseProfileConfig(source), result };
}));
