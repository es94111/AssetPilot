// 股票交易匯入看得懂的買賣類型。Node 與 Go 共用同一份案例。
import { cross, lib, save } from '../cases-kit.mjs';

const { parseImportedTradeType } = await lib('stockTradeImport');
const words = ['買進', '買入', '買', '現買', '現股買進', '現股買入', '普通買進', '整股買進', '零股買進', '盤後買進', '定期定額買進', 'buy', 'bought', 'b',
  '賣出', '賣', '現賣', '現股賣出', '普通賣出', '整股賣出', '零股賣出', '盤後賣出', 'sell', 'sold', 's',
  '股利', '現金股利', '配股', '融資買進', '融資賣出', '融券買進', '融券賣出', '沖買', '沖賣', '買賣', '買進賣出', '買 進', 'buy to cover', 'sell short', 'bs', 'dividend', '', '-', '1'];
const cases = [(s) => s, (s) => s.toUpperCase(), (s) => s.charAt(0).toUpperCase() + s.slice(1)];
const around = ['', ' ', '\t', '\n', '\u3000', '\u00a0', '\ufeff', '\u0085', '\u200b', '「', 'x'];
save('import-trade-types', [
  ...cross(words, cases, around, ['', ' ', '\r\n', '。']).map(([word, change, before, after]) => before + change(word) + after),
  null, true, false, 0, 1, ['buy'], ['buy', 'sell'], [null, 'buy'], {}, [],
].map((input) => ({ in: input, out: parseImportedTradeType(input) })));
