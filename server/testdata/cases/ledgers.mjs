// 帳本邀請的信箱：整理後的寫法與是否接受。
import { lib, pick, rnd, save, series, int } from '../cases-kit.mjs';

const { isValidLedgerEmail, normalizeLedgerEmail } = await lib('ledgerCore');
const fixed = [
  '', ' ', '@', 'a@b', 'a@b.c', 'a@.c', 'a@b.', 'a@.b.', 'a@..', 'a@...', 'a@.', '@b.c', 'a@@b.c', 'a@b@c.d', 'a..b@c.d', 'a.@b.c',
  'x,y@b.c', '<a>@b.c', '"a b"@c.d', 'a b@c.d', 'a@b c.d', 'a@b.c d', 'a\n@b.c', 'a@b.c\n', '\ufeffA@B.C\u3000', 'a\ufeff@b.c', 'a\u00a0@b.c', 'a\u0085@b.c', 'a\u200b@b.c',
  '名字@例え.テスト', '🌕@🌕.🌕', 'ÀÉ@Ü.DE', 'ΑΣ@ΑΣ.GR', 'İ@I.TR', 'ẞ@SS.DE', `${'a'.repeat(300)}@b.c`, 'a@b.c;d@e.f', 'a@[127.0.0.1]',
];
const parts = ['a', 'B', '1', '.', '..', '@', '@', ' ', '\t', '\u2003', '\u200b', '_', '+', '-', ',', '台', '🌕', 'Σ', 'example', 'TEST'];
save('ledger-email', [
  ...fixed,
  ...series(1500, () => series(int(1, 9), () => pick(parts)).join('')),
  ...series(1500, () => `${pick(parts)}${rnd() < 0.8 ? 'x' : ''}@${pick(parts)}${rnd() < 0.8 ? '.' : ''}${pick(parts)}`),
].map((text) => {
  const email = normalizeLedgerEmail(text);
  return { text, email, valid: isValidLedgerEmail(email) };
}));
