// 股票金額取到整數或分：剛好一半時往正的方向。Node 與 Go 共用同一份案例。
import { int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const { roundStockMoney } = await lib('stockHelpers');
save('stock-rounding', series(4000, () => {
  const value = pick([541.795, -541.795, 1.005, -1.005, 0.5, -0.5, -0.001, 0, 1e21, 1e-9, int(-1e6, 1e6) / 1000, int(-1e6, 1e6) / 2, (rnd() - 0.5) * 1e6]);
  const currency = pick(['TWD', 'USD']);
  return { value, currency, out: roundStockMoney(value, currency) };
}));
