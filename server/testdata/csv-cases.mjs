// Reconciliation receives decoded text in a JSON body. Keep the original
// bytes for the reference fixtures so a replacement decoder can be tested too.
const profile = { columns: { date: '日期', amount: '金額', description: '摘要' } };
const header = '日期,金額,摘要\r\n';
const utf8 = (scenario, text, mapping = profile) => ({
  scenario, bytes: Buffer.from(text), encoding: 'utf-8', profile: mapping,
});

export function decodeStatement({ encoding, bytes }) {
  return new TextDecoder(encoding, { fatal: true, ignoreBOM: true }).decode(bytes);
}

export function importStatements() {
  const bulk = '\uFEFF' + header + Array.from({ length: 10000 }, (_, i) =>
    '2026/09/21,' + (i % 2 ? i + 1 : -(i + 1)) + ',"對帳,' + (i + 1) + '"',
  ).join('\r\n');
  const chinese = Buffer.from('a4a4a4e5', 'hex'); // 中文 in Big5
  return [
    utf8('bom-10000', bulk),
    utf8('short-last-row', bulk + '\r\n2026/09/21'),
    utf8('missing-columns', '日期\r\n2026/09/21'),
    {
      scenario: 'big5',
      encoding: 'big5',
      profile: { columns: { date: 'date', amount: 'amount', description: 'memo' } },
      bytes: Buffer.concat([
        Buffer.from('date,amount,memo\r\n2026/09/21,"(1,234.50)",'), chinese,
        Buffer.from('\r\n2026/09/21,.5,'), chinese,
      ]),
    },
  ];
}

export function csvBoundaryCases() {
  return [
    ...importStatements(),
    utf8('split', '對帳單\n日期;借;貸;摘要\n2024/02/29;12;;餐飲\n2024/02/29;;;空白\n2024/03/01;;50;退款', {
      skipRows: 1, delimiter: ';', columns: { date: '日期', debit: '借', credit: '貸', description: '摘要' },
    }),
    utf8('empty', ''),
    utf8('skip-all', header, { ...profile, skipRows: 1 }),
    utf8('no-mapping', header, {}),
    utf8('no-date', header, { columns: { amount: '金額' } }),
    utf8('no-amount', header, { columns: { date: '日期' } }),
    utf8('mixed-amount', header, { columns: { date: '日期', amount: '金額', debit: '借' } }),
    utf8('too-many', header + '2024/02/29,1,x\n'.repeat(20001)),
    utf8('utf16-limits', [
      '日期,金額,摘要,帳戶,識別碼',
      ['2026/09/21', '-1', '文'.repeat(499) + '😀', '戶'.repeat(63) + '😀', 'x'.repeat(127) + '😀'].join(','),
      ['2026/09/21', '-1', '文'.repeat(101) + '😀', '戶'.repeat(62) + '😀', ''].join(','),
    ].join('\n'), { columns: { ...profile.columns, account: '帳戶', fitid: '識別碼' } }),
  ];
}
