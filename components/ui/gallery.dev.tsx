'use client';

/**
 * 元件一覽，只在開發時看，不會進正式版：檔名是 .dev.tsx，沒有任何頁面匯入它。
 * 看法寫在 components/ui/README.md。
 */
import { Eye, EyeOff, Moon, Pencil, Plus, Sun, Trash2 } from 'lucide-react';
import { useState, type ReactNode } from 'react';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button, IconButton } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { Change } from '@/components/ui/Change';
import { Chip } from '@/components/ui/Chip';
import { DateHeader } from '@/components/ui/DateHeader';
import {
  Dialog, DialogClose, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle,
} from '@/components/ui/dialog';
import { EmptyState } from '@/components/ui/EmptyState';
import { Field, SearchField, SelectField, TextareaField } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { Progress } from '@/components/ui/Progress';
import { Row } from '@/components/ui/Row';
import { Segmented } from '@/components/ui/Segmented';
import { Sheet } from '@/components/ui/Sheet';
import { Skeleton, SkeletonRows } from '@/components/ui/Skeleton';
import { Switch } from '@/components/ui/Switch';
import { Tabs } from '@/components/ui/Tabs';
import { Ticket, TicketPart } from '@/components/ui/Ticket';
import { useToast } from '@/components/ui/Toast';
import { useGainColor, useHideAmounts } from '@/lib/displayPreferences';

const TODAY = '2026-12-24';
const CATEGORIES = [
  '早餐', '咖啡', '捷運', '日用品', '房租', '訂閱', '課程', '薪資', '寵物', '機票', '看病', '其他',
];

function Block({ title, children }: { title: string; children: ReactNode }) {
  return (
    <div className="min-w-0">
      <h2 className="type-sub mb-2 text-text2">{title}</h2>
      {children}
    </div>
  );
}

function Amounts() {
  return (
    <Card className="space-y-3">
      <CardHeader title="金額" link={{ href: '/finance/transactions', label: '交易' }} />
      <p className="type-hero-mobile tablet:type-hero"><Money value={7264} symbol fit /></p>
      <p className="type-amount-large"><Money value={1859344} symbol fit /></p>
      <div className="flex flex-wrap items-baseline gap-x-5 gap-y-2">
        <Money className="type-amount-mid" value={-1247.78} currency="USD" />
        <Money className="type-amount-mid" value={50000} currency="KRW" />
        <Money className="type-amount-mid" value={1200} currency="JPY" />
        <Money className="type-amount-mid" value={12.5} currency="EUR" />
        <Money className="type-amount-mid" value={1859344} format="short" />
        <Money className="type-amount-mid" value={null} />
      </div>
      <div className="flex flex-wrap items-center gap-x-5 gap-y-2 type-amount-row">
        <Change value={12640} percent={3.81} />
        <Change value={-3520.5} percent={-1.2} format="price" />
        <Change value={0} percent={0} />
        <Change percent={31.06} tag />
        <Change percent={-3.81} tag />
        <Change value={null} />
      </div>
      <div className="grid grid-cols-[repeat(auto-fill,minmax(5.5rem,1fr))] gap-3">
        {[987654321, 123456, -1234567890].map((value) => (
          <div key={value} className="min-w-0 rounded-control bg-surface2 p-3">
            <p className="type-sub text-text2">放得下</p>
            <p className="type-amount-mid"><Money value={value} symbol fit /></p>
          </div>
        ))}
      </div>
    </Card>
  );
}

function Lists() {
  return (
    <Card padded={false}>
      <CardHeader title="最近交易" link={{ href: '/finance/transactions', label: '交易' }} className="px-4 pt-4" />
      <DateHeader date="2026-12-24" today={TODAY} total={-306} />
      <Row icon={<CategoryIcon name="捷運" parent="交通" />} title="捷運" detail="悠遊卡" amount={<Money value={-36} kind="expense" />} href="#a" />
      <Row icon={<CategoryIcon name="午餐" parent="餐飲" />} title="和同事在公司附近吃的日式定食午餐" detail="玉山信用卡 · 報帳用" amount={<Money value={270} kind="expense" />} href="#b" selected />
      <Row icon={<CategoryIcon name="訂閱" parent="娛樂" />} title="ChatGPT" detail="國泰 CUBE 卡" amount={<Money value={655} kind="expense" />} amountDetail={<Money value={-20} currency="USD" />} onClick={() => {}} />
      <DateHeader date="2026-12-23" today={TODAY} total={68500} />
      <Row icon={<CategoryIcon name="薪資" kind="income" />} title="薪資" detail="台新銀行" amount={<Money value={68500} kind="income" />} />
      <Row icon={<CategoryIcon name="轉帳" />} title="轉帳" detail="台新銀行 → 悠遊卡" amount={<Money value={1000} kind="transfer" />} />
      <DateHeader date="2025-12-31" today={TODAY} />
      <Row title="沒有圖示的一列" detail="設定頁用" trailing={<IconButton label="編輯" icon={<Pencil />} />} />
    </Card>
  );
}

function Controls() {
  const show = useToast();
  const [kind, setKind] = useState('expense');
  const [picked, setPicked] = useState(['餐飲']);
  const [query, setQuery] = useState('咖啡');
  const [remind, setRemind] = useState(true);
  const [sheet, setSheet] = useState(false);
  const [dialog, setDialog] = useState(false);
  return (
    <Card className="space-y-4">
      <CardHeader title="按鈕與輸入" />
      <div className="flex flex-wrap gap-2">
        <Button onClick={() => setSheet(true)}><Plus aria-hidden="true" />記一筆</Button>
        <Button variant="outline" onClick={() => setDialog(true)}>刪除…</Button>
        <Button variant="secondary">淡底</Button>
        <Button variant="ghost">取消</Button>
        <Button variant="danger">刪除</Button>
        <Button variant="destructive"><Trash2 aria-hidden="true" />刪除帳本</Button>
        <Button loading>儲存</Button>
        <Button disabled>不能按</Button>
        <IconButton label="編輯" icon={<Pencil />} />
        <IconButton label="編輯" icon={<Pencil />} variant="outline" />
      </div>
      <div className="flex flex-wrap gap-2">
        <Button variant="outline" onClick={() => show('已儲存', 'success')}>成功通知</Button>
        <Button variant="outline" onClick={() => show('已刪除「午餐」', 'success', { action: { label: '復原', onClick: () => show('已復原') } })}>可以復原</Button>
        <Button variant="outline" onClick={() => show('沒有存到，請確認網路後再試一次。', 'error')}>錯誤通知</Button>
      </div>
      <Segmented label="類型" value={kind} onChange={setKind} options={[{ value: 'expense', label: '支出' }, { value: 'income', label: '收入' }, { value: 'transfer', label: '轉帳' }]} />
      <div className="flex flex-wrap gap-2">
        {['餐飲', '交通', '本月'].map((name) => (
          <Chip key={name} selected={picked.includes(name)} onClick={() => setPicked((old) => (old.includes(name) ? old.filter((one) => one !== name) : [...old, name]))}>{name}</Chip>
        ))}
      </div>
      <Tabs label="投資" current="portfolio" items={[{ id: 'portfolio', label: '持股', href: '#1' }, { id: 'tx', label: '買賣', href: '#2' }, { id: 'dividends', label: '股利', href: '#3' }, { id: 'realized', label: '已實現', href: '#4' }, { id: 'settings', label: '設定', href: '#5' }]} />
      <SearchField label="搜尋交易" value={query} onChange={setQuery} />
      <div className="grid gap-4 tablet:grid-cols-2">
        <Field label="金額" inputMode="decimal" placeholder="0" suffix="元" />
        <Field label="名稱" optional hint="沒填會用分類的名稱" />
        <SelectField label="帳戶" options={['玉山信用卡', '台新銀行', '現金']} />
        <Field label="日期" type="date" defaultValue={TODAY} error="日期不能晚於今天" />
        <TextareaField label="備註" optional className="tablet:col-span-2" />
      </div>
      <Switch label="繳款提醒" hint="繳款日前三天通知" checked={remind} onChange={setRemind} />
      <Switch label="沒有開的開關" checked={false} onChange={() => {}} />
      <Switch label="不能改的開關" checked disabled onChange={() => {}} />
      <Sheet
        open={sheet}
        onOpenChange={setSheet}
        title="午餐"
        description="12/24 週四"
        footer={<><Button variant="ghost" onClick={() => setSheet(false)}>取消</Button><Button onClick={() => { setSheet(false); show('已儲存', 'success'); }}>儲存</Button></>}
      >
        <div className="space-y-4">
          <p className="type-amount-large"><Money value={270} kind="expense" /></p>
          <Field label="名稱" defaultValue="午餐" />
          <SelectField label="分類" options={['午餐', '晚餐']} />
          <TextareaField label="備註" optional />
          <Field label="標籤" optional />
          <Field label="商家" optional />
        </div>
      </Sheet>
      <Dialog open={dialog} onOpenChange={setDialog}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>刪除這筆交易？</DialogTitle>
            <DialogDescription>午餐 270 元會從帳本移除，刪除後 8 秒內可以復原。</DialogDescription>
          </DialogHeader>
          <DialogFooter>
            <DialogClose render={<Button variant="ghost" />}>取消</DialogClose>
            <Button variant="danger" onClick={() => setDialog(false)}>刪除</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </Card>
  );
}

function Status() {
  return (
    <>
      <Block title="進度">
        <Card className="space-y-5">
          <Progress label="本月預算" value={27264} max={42000} kept={8600} today={0.77}><span>已花 <Money value={27264} /></span><span>還能花 <Money value={14736} /></span></Progress>
          <Progress label="餐飲預算" value={8600} max={10000} today={0.77}><span>用了 86%</span></Progress>
          <Progress label="娛樂預算" value={3900} max={3000}><span className="text-danger">超過 <Money value={900} /></span></Progress>
          <Progress label="旅遊基金" kind="goal" value={62000} max={100000}><span>存了 62%</span></Progress>
          <Progress label="還沒花" value={0} max={3000} />
        </Card>
      </Block>
      <Block title="票券">
        <Ticket>
          <TicketPart><h3 className="type-section">接下來 7 天</h3></TicketPart>
          {[['12/28', '週一', '房租', 18000], ['12/30', '週三', '玉山信用卡帳單，包含年底旅遊的機票與住宿', 23450]].map(([day, week, name, amount]) => (
            <TicketPart key={day} className="flex items-center gap-4">
              <p className="type-section">{day}<span className="type-tiny block text-text2">{week}</span></p>
              <div className="flex min-w-0 flex-1 flex-wrap justify-end gap-x-3">
                <p className="type-row min-w-0 grow basis-[6.5rem]">{name}</p>
                <Money className="type-amount-row" value={amount} />
              </div>
            </TicketPart>
          ))}
        </Ticket>
      </Block>
      <Block title="空白"><Card><EmptyState title="這個月還沒有交易" hint="記下第一筆，就會看到錢花在哪裡。" action={<Button>記一筆</Button>} /></Card></Block>
      <Block title="卡片裡的空白"><Card><EmptyState compact title="沒有即將到期的帳單" /></Card></Block>
      <Block title="錯誤"><Card padded={false}><ErrorState onRetry={() => {}} /></Card></Block>
      <Block title="載入中"><Card padded={false}><SkeletonRows count={3} /><div className="p-4"><Skeleton className="h-24" /></div></Card></Block>
    </>
  );
}

export default function Gallery() {
  const [hidden, setHidden] = useHideAmounts();
  const [gain, setGain] = useGainColor();
  const toggleTheme = () => document.documentElement.classList.toggle('dark-mode');
  return (
    <main className="mx-auto max-w-content p-4 tablet:p-8">
      <header className="mb-4 flex flex-wrap items-center gap-2">
        <h1 className="type-title me-auto">元件一覽</h1>
        <IconButton label="切換深色" icon={<><Sun className="dark:hidden" /><Moon className="hidden dark:block" /></>} onClick={toggleTheme} />
        <IconButton label={hidden ? '顯示金額' : '隱藏金額'} icon={hidden ? <EyeOff /> : <Eye />} onClick={() => setHidden(!hidden)} />
        <Segmented label="漲跌顏色" value={gain} onChange={setGain} options={[{ value: 'red', label: '紅漲' }, { value: 'green', label: '綠漲' }]} />
      </header>
      <div className="grid items-start gap-6 desktop:grid-cols-2">
        <div className="min-w-0 space-y-6">
          <Amounts />
          <Lists />
          <Card>
            <CardHeader title="分類" level={3} />
            <div className="grid grid-cols-[repeat(auto-fill,minmax(4.5rem,1fr))] gap-3">
              {CATEGORIES.map((name) => (
                <div key={name} className="type-sub grid justify-items-center gap-1.5 text-text2"><CategoryIcon name={name} />{name}</div>
              ))}
            </div>
            <div className="mt-3 flex flex-wrap gap-2">{CATEGORIES.slice(0, 5).map((name) => <CategoryIcon key={name} name={name} size="sm" />)}</div>
          </Card>
          <Controls />
        </div>
        <div className="min-w-0 space-y-6"><Status /></div>
      </div>
    </main>
  );
}
