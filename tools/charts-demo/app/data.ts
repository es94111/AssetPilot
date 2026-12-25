// 展示用的假資料。基本款和設計稿的示範帳本相同，才能並排比較。
import type { SkyHeroData } from '@/components/charts';
import { addDays } from '@/lib/reportHeatmap';

const daily = [18185, 342, 268, 1215, 2640, 486, 219, 870, 305, 1790, 254, 1866, 640, 233, 318, 841, 276, 1034, 912, 655, 454, 616, 512, 306];
const cumLast = [18120, 18215, 18625, 18913, 20893, 21533, 21738, 22068, 23570, 23985, 24253, 24643, 27003, 27515, 27748, 28049, 29939, 30203, 30943, 32463, 32829, 33231, 34264, 36480, 36868, 38108, 38763, 39053, 39865, 40970];
const previousDaily = cumLast.map((v, i) => v - (cumLast[i - 1] ?? 0));
const sum = (list: readonly number[]) => list.reduce((a, b) => a + b, 0);

export const base: SkyHeroData = {
  yearMonth: '2026-12', current: true, daysInMonth: 31, daysLeft: 8, income: 68500, expense: 35237, net: 33263,
  budget: { total: 45000, fixedLeft: 2499, left: 7264, perDay: 910 }, previous: { expense: 36480 }, daily, previousDaily,
  upcoming: { items: [{ kind: 'recurring', date: '2026-12-27', type: 'expense', amount: 699 }, { kind: 'recurring', date: '2026-12-30', type: 'expense', amount: 1800 }] },
};

function month(change: Partial<SkyHeroData> & { total?: number | null; fixedLeft?: number }): SkyHeroData {
  const { total = 45000, fixedLeft = 2499, ...rest } = change;
  const d = { ...base, ...rest }, expense = sum(d.daily), daysLeft = d.daysInMonth - d.daily.length + 1;
  const left = (total ?? 0) - expense - fixedLeft;
  return { ...d, daysLeft, expense, net: d.income - expense, budget: total === null ? null : { total, fixedLeft, left, perDay: left > 0 ? Math.floor(left / daysLeft / 10) * 10 : null } };
}

const small = [95, 342, 268, 1215, 640, 486, 219, 870, 305, 790, 254, 866];
export const heroes: [string, string, SkyHeroData, { hour?: number; hidden?: boolean }?][] = [
  ['base', '一般：預算內', base],
  ['dawn', '清晨', base, { hour: 6.2 }],
  ['dusk', '黃昏', base, { hour: 17.3 }],
  ['night', '夜晚', base, { hour: 21.7 }],
  ['day1', '1 號只有一天，付了房租', month({ daily: [18185], income: 0, previous: { expense: 18120 } })],
  ['day1-zero', '1 號還沒花錢', month({ daily: [0], income: 0, previous: { expense: 18120 } })],
  ['no-last', '上個月沒有資料', month({ previousDaily: [], previous: { expense: 0 } })],
  ['no-budget', '沒有設總預算', month({ total: null })],
  ['new-user', '全新的帳本', month({ total: null, income: 0, daily: Array(24).fill(0), previousDaily: [], previous: null })],
  ['over', '已經超出預算', month({ total: 32000 })],
  ['over-early', '月初就超出', month({ total: 15000, daily: daily.slice(0, 4), previous: { expense: 18913 } })],
  ['tight', '扣掉固定支出會超出', month({ total: 36500 })],
  ['past', '過去的月份，預算內', { ...month({ total: 45000, fixedLeft: 0, current: false, yearMonth: '2026-11', daysInMonth: 30, daily: previousDaily, previousDaily: [...daily, 420, 380, 1210, 260, 940, 310, 2200], income: 68500, previous: { expense: 40957 } }), daysLeft: 0 }],
  ['past-over', '過去的月份，超出', { ...month({ total: 36000, fixedLeft: 0, current: false, yearMonth: '2026-11', daysInMonth: 30, daily: previousDaily, previousDaily: [...daily, 420, 380, 1210, 260, 940, 310, 2200], income: 68500 }), daysLeft: 0 }],
  ['rent', '20 號付了一筆很大的房租', month({ daily: [...small, 420, 233, 318, 841, 276, 534, 412, 24000, 454, 616], previousDaily: [...small, 380, 199, 410, 700, 305, 480, 390, 24000, 510, 420, 700, 350, 280, 600, 410, 220, 380, 900], previous: { expense: 33000 } })],
  ['last-day', '這個月的最後一天', month({ daily: [...daily, 420, 380, 1210, 260, 940, 310, 800], previous: { expense: 40970 }, fixedLeft: 0 })],
  ['huge', '九位數金額', month({ total: 456_789_000, fixedLeft: 12_345_678, income: 987_654_321, daily: daily.map((v) => v * 9000 + 123), previousDaily: previousDaily.map((v) => v * 9100 + 77), previous: { expense: 331_968_000 } })],
  ['hidden', '隱藏金額', base, { hidden: true }],
];

export const net = {
  dates: ['01-31', '02-28', '03-31', '04-30', '05-31', '06-30', '07-31', '08-31', '09-30', '10-31', '11-30', '12-24'].map((d) => `2026-${d}`),
  values: [1398200, 1421500, 1467900, 1452300, 1519800, 1573400, 1612300, 1664800, 1701200, 1748900, 1817164, 1859344],
};
const weekly = [1030, 1030, 1040, 1070, 1065, 1090, 1090, 1085, 1105, 1090, 1100, 1090, 1090, 1100, 1115, 1095, 1110, 1130, 1155, 1160, 1170, 1205, 1195, 1235, 1230, 1240, 1245, 1255, 1275, 1260, 1270, 1275, 1265, 1275, 1265, 1270, 1285, 1315, 1320, 1335, 1360, 1375, 1390, 1420, 1430, 1425, 1445, 1450, 1460, 1460, 1445, 1465];
const week = (i: number) => addDays('2026-12-24', (i - 51) * 7);
export const stock = {
  dates: weekly.map((_, i) => week(i)), values: weekly,
  marks: [
    { date: week(2), kind: 'buy' as const, label: '買 30', value: 1055 }, { date: week(14), kind: 'buy' as const, label: '買 30', value: 1098 },
    { date: week(27), kind: 'buy' as const, label: '買 20', value: 1222 }, { date: week(33), kind: 'dividend' as const, label: '息 450' }, { date: week(44), kind: 'sell' as const, label: '賣 10', value: 1430 },
  ],
};
export const mine = weekly.map((v, i) => Number(((v / 1030 - 1) * 62 + Math.sin(i / 3) * 1.8).toFixed(2)));
export const market = weekly.map((v, i) => Number(((v / 1030 - 1) * 48 + Math.cos(i / 4) * 2.2 - 2.2).toFixed(2)));
export const long = Array.from({ length: 900 }, (_, i) => 100 + Math.sin(i / 40) * 12 + i / 20 + ((i * 7919) % 13) / 3);

export const flow = [[68500, 41230], [68500, 38910], [92000, 45600], [68500, 40970], [68500, 40970], [68500, 35237]].map(([income, expense], i) => ({ id: `2026-${i + 7}`, label: `${i + 7}月`, title: `2026 年 ${i + 7} 月`, values: [income, expense] }));
export const dividends = [0, 0, 1350, 0, 0, 2210, 8400, 4100, 1075, 0, 1790, 0].map((paid, i) => ({ id: `d${i}`, label: `${i + 1}月`, title: `2026 年 ${i + 1} 月`, values: [paid, i === 11 ? 3150 : i === 10 ? 900 : 0] }));
export const spending = [
  ['居住', 19449, 9], ['餐飲', 9194, 1], ['購物', 2429, 3], ['交通', 1521, 2], ['娛樂', 1456, 6], ['醫療保健', 820, 4], ['人情往來與紅白包', 368, 8],
].map(([name, amount, color]) => ({ id: String(name), name: String(name), amount: Number(amount), color: `var(--cat${color})` }));

export const december = Object.fromEntries(daily.map((v, i) => [`2026-12-${String(i + 1).padStart(2, '0')}`, v]));
export const year = Object.fromEntries(Array.from({ length: 358 }, (_, i) => [addDays('2026-01-01', i), i % 9 === 4 ? 0 : i % 30 === 0 ? 18000 : ((i * 7919) % 97) * 14 + 60]));
