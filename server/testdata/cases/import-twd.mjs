// 匯入一般交易的檔案沒有台幣金額時，算出的台幣金額。Node 與 Go 共用同一份案例。
import { int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const { importedTwdAmount } = await lib('transactionImportAmount');
save('import-twd', series(4000, () => {
  const amount = pick([1, 100, 1500, 12.5, 0.01, 0.1, 33.33, 999999.99, 1e15, int(1, 1e6) / 100, rnd() * 1000]);
  const row = {
    amount, originalAmount: pick([amount, amount, amount, 100, 0, amount + 0.01]),
    currency: pick(['TWD', 'twd', 'USD', 'usd', 'JPY', 'Twd', '美元']), fxRate: pick([1, 32, 31.1234, 0.2134, 0.005, 1.5, rnd() * 40]),
  };
  return { ...row, out: importedTwdAmount(row) };
}));
