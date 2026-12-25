'use client';

import { useEffect, useState, type ReactNode } from 'react';
import { Bars, Heatmap, Line, Segments, SkyHero, SkyStage, Spark } from '@/components/charts';
import * as D from './data';

const Card = ({ name, title, note, children }: { name: string; title: string; note?: string; children: ReactNode }) => (
  <section className="demo-card" data-shot={name}><h4>{title}{note && <small>{note}</small>}</h4>{children}</section>
);
const flowSeries = [{ id: 'in', name: '收入', color: 'var(--income)' }, { id: 'out', name: '支出', color: 'var(--expense-chart)' }];
const paidSeries = [{ id: 'paid', name: '已領', color: 'var(--income)' }, { id: 'next', name: '預估', color: 'var(--income)', hatched: true }];
const left = { name: '結餘', of: (v: readonly (number | null)[]) => (v[0] ?? 0) - (v[1] ?? 0) };

/** ?theme=dark、?only=base,over、?part=hero|cards。改主題只換 class，和正式網站一樣。 */
export default function Page() {
  const [query, setQuery] = useState<URLSearchParams | null>(null);
  const [step, setStep] = useState(0);
  useEffect(() => {
    const q = new URLSearchParams(location.search);
    document.documentElement.classList.toggle('dark-mode', q.get('theme') === 'dark');
    setQuery(q);
  }, []);
  if (!query) return null;
  const only = query.get('only')?.split(','), part = query.get('part');
  const live = { ...D.base, daily: D.base.daily.map((v, i) => (i > 5 ? v + step * 60 : v)) };
  return (
    <>
      <nav className="demo-bar">
        <a href="?theme=light">淺色</a><a href="?theme=dark">深色</a><a href="?part=hero">只看天空</a><a href="?part=cards">只看圖表</a>
        <button type="button" onClick={() => setStep(step + 1)}>更新數字（不該重播動畫）</button>
      </nav>
      {part !== 'cards' && D.heroes.filter(([id]) => !only || only.includes(id)).map(([id, name, data, more]) => (
        <section key={id} className="demo-case" data-shot={`hero-${id}`}>
          <Stage hour={more?.hour ?? 14.5} label={name}>
            <SkyHero data={id === 'base' && step ? live : data} hidden={more?.hidden} budgetHref="#budget" categoriesHref="#categories" />
          </Stage>
        </section>
      ))}
      {part !== 'cards' && !only && (
        <>
          <section className="demo-case" data-shot="hero-loading"><Stage hour={14.5} label="讀取中"><SkyHero data={null} /></Stage></section>
          <section className="demo-case" data-shot="hero-error"><Stage hour={14.5} label="讀取失敗"><SkyHero data={null} state="error" onRetry={() => {}} /></Stage></section>
        </>
      )}
      {(!only || only.includes('home')) && part !== 'cards' && <Home />}
      {part !== 'hero' && <Cards />}
    </>
  );
}

const Stage = ({ hour, label, children }: { hour: number; label: string; children: ReactNode }) => (
  <SkyStage hour={hour}><div className="demo-hero" title={label}><div className="demo-hero-col">{children}</div></div></SkyStage>
);

/** 和設計稿並排比較用：天空鋪到頂欄和右欄後面。也是整合時的範例。 */
function Home() {
  return (
    <section className="demo-home" data-shot="home">
      <SkyStage hour={14.5}>
        <header className="demo-top" data-quiet><b>首頁</b><span>‹　2026 年 12 月　›</span><i>搜尋交易、帳戶、股票</i></header>
        <div className="demo-cols">
          <div><SkyHero data={D.base} budgetHref="#budget" categoriesHref="#categories" /><div className="demo-card demo-todo">3 張發票待確認</div></div>
          <div>
            <div className="demo-card"><h4>總資產</h4><Line height={120} dates={D.net.dates} series={[{ id: 'n', name: '總資產', values: D.net.values }]} /></div>
            <div className="demo-card"><h4>每日消費</h4><Heatmap month="2026-12" today="2026-12-24" amounts={D.december} /></div>
          </div>
        </div>
      </SkyStage>
    </section>
  );
}

function Cards() {
  const gaps = D.net.values.map((v, i) => (i === 3 || i === 4 || i === 6 ? null : v));
  const line = { dates: D.net.dates, series: [{ id: 'n', name: '總資產', values: D.net.values }] };
  return (
    <div className="demo-grid">
      <Card name="line-net" title="總資產"><Line {...line} conclusion={(m) => `比上月底多 ${m(42180)}`} /></Card>
      <Card name="line-stock" title="台積電" note="成本線、買賣點、除息點"><Line kind="price" dates={D.stock.dates} series={[{ id: 's', name: '股價', values: D.stock.values }]} reference={{ value: 1112.91, name: '我的成本' }} shade marks={D.stock.marks} /></Card>
      <Card name="line-compare" title="績效" note="兩條線"><Line kind="percent" dates={D.stock.dates} series={[{ id: 'a', name: '我的投資', values: D.mine }, { id: 'b', name: '大盤', values: D.market }]} conclusion="近一年比大盤多 4.2 個百分點" /></Card>
      <Card name="line-gap" title="中間缺資料"><Line dates={D.net.dates} series={[{ id: 'n', name: '總資產', values: gaps }]} /></Card>
      <Card name="line-area" title="已領股利累計" note="從 0 開始的面積"><Line area dates={D.net.dates} series={[{ id: 'n', name: '累計股利', values: [0, 0, 1350, 1350, 1350, 3560, 11960, 16060, 17135, 17135, 18925, 18925] }]} /></Card>
      <Card name="line-loss" title="賠錢的股票"><Line kind="price" dates={D.stock.dates.slice(20)} series={[{ id: 's', name: '股價', values: D.stock.values.slice(0, 32).map((v) => 200 - (v - 1030) / 20) }]} reference={{ value: 205.8, name: '我的成本' }} shade /></Card>
      <Card name="line-single" title="只有一筆"><Line dates={['2026-12-24']} series={[{ id: 'n', name: '總資產', values: [1859344] }]} /></Card>
      <Card name="line-long" title="900 天"><Line kind="price" dates={D.long.map((_, i) => new Date(Date.UTC(2024, 6, 8 + i)).toISOString().slice(0, 10))} series={[{ id: 'l', name: '股價', values: D.long }]} /></Card>
      <Card name="line-big" title="九位數"><Line dates={D.net.dates} series={[{ id: 'n', name: '總資產', values: D.net.values.map((v) => v * 531) }]} /></Card>
      <Card name="line-hidden" title="隱藏金額"><Line {...line} hidden conclusion={(m) => `比上月底多 ${m(42180)}`} /></Card>
      <Card name="line-empty" title="沒有資料"><Line dates={[]} series={[]} emptyText="有兩個月的紀錄就會出現走勢" /></Card>
      <Card name="line-loading" title="讀取中"><Line {...line} state="loading" /></Card>
      <Card name="line-error" title="讀取失敗"><Line {...line} state="error" onRetry={() => {}} /></Card>
      <Card name="bars-flow" title="月收支"><Bars series={flowSeries} groups={D.flow} extra={left} conclusion={(m) => `近 6 個月平均每月存下 ${m(28_597)}`} updating /></Card>
      <Card name="bars-dividend" title="股利"><Bars mode="stack" series={paidSeries} groups={D.dividends} conclusion={(m) => `今年已領 ${m(18925)}，預估再領 ${m(4050)}`} /></Card>
      <Card name="bars-net" title="只看結餘" note="有正有負"><Bars series={[{ id: 'n', name: '結餘', color: 'var(--text2)' }]} groups={[12000, -8400, 23000, 0, -31000, 33263].map((v, i) => ({ id: `${i}`, label: `${i + 7}月`, values: [i === 3 ? null : v] }))} /></Card>
      <Card name="bars-one" title="只有一個月"><Bars series={flowSeries} groups={D.flow.slice(5)} extra={left} /></Card>
      <Card name="bars-empty" title="沒有資料"><Bars series={flowSeries} groups={[]} emptyText="這段期間沒有收支" /></Card>
      <Card name="bars-hidden" title="隱藏金額"><Bars series={flowSeries} groups={D.flow} extra={left} hidden /></Card>
      <Card name="segments" title="花在哪裡"><Segments name="12 月支出分類" items={D.spending} onPick={() => {}} /></Card>
      <Card name="segments-big" title="長名稱、九位數、撞色"><Segments name="支出分類" items={D.spending.map((s, i) => ({ ...s, name: i === 1 ? '餐飲與外送平台訂閱服務費用' : s.name, amount: s.amount * 23_001, color: i === 2 ? 'var(--cat1)' : s.color }))} /></Card>
      <Card name="segments-one" title="只有一類"><Segments name="支出分類" items={D.spending.slice(1, 2)} /></Card>
      <Card name="segments-empty" title="沒有資料"><Segments name="支出分類" items={[]} emptyText="記了支出就會出現分類" /></Card>
      <Card name="heat-month" title="每日消費"><Heatmap month="2026-12" today="2026-12-24" amounts={D.december} onPick={() => {}} /></Card>
      <Card name="heat-empty" title="每日消費" note="還沒有支出"><Heatmap month="2026-12" today="2026-12-03" amounts={{}} /></Card>
      <Card name="heat-year" title="整年"><Heatmap from="2026-01-01" to="2026-12-31" today="2026-12-24" amounts={D.year} /></Card>
      <Card name="spark" title="小走勢線">
        <div style={{ display: 'grid', gap: 12 }}>{[D.stock.values.slice(-20), [...D.stock.values.slice(0, 20)].reverse(), [3, 4, null, null, 6, 5, 7], [5], [5, 5, 5]].map((v, i) => <div key={i} style={{ display: 'flex', gap: 16, alignItems: 'center' }}><Spark values={v} color={i === 0 ? 'var(--up)' : i === 1 ? 'var(--down)' : undefined} label="近 20 週走勢" /><span>{['台積電', '長榮', '缺資料', '只有一筆', '沒有變動'][i]}</span></div>)}</div>
      </Card>
    </div>
  );
}
