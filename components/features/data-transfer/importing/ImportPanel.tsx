'use client';

import { FileSpreadsheet, Upload } from 'lucide-react';
import { useEffect, useMemo, useRef, useState } from 'react';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { useT } from '@/components/i18n/I18nProvider';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import Disclosure from '@/components/ui/Disclosure';
import { SelectField } from '@/components/ui/Field';
import { announceTransactionsChanged } from '@/hooks/useTransactionsChanged';
import { useReferenceLoad } from '@/hooks/useReferenceData';
import { notifyDataChanged, REFERENCE_SCOPE } from '@/lib/clientApi';
import { readCsv, type CsvFile } from '@/lib/csvRows';
import { useHideAmounts } from '@/lib/displayPreferences';
import { referenceKey } from '@/lib/referenceData';
import { readTextFile } from '@/lib/textFile';
import { Note } from '../Note';
import { useLeaveWarning } from '../useLeaveWarning';
import { checkRows, replyWithFileRows, sendable, validDate, withFileRows, type Known } from './check';
import { guessMapping, guessModule, mapRows, missingFields, read, type Mapping, type Row } from './mapping';
import { MappingFields } from './MappingFields';
import { MODULES, moduleOf, type ModuleKey } from './modules';
import { ImportPreview } from './ImportPreview';
import { ImportProgressBar, useRunningImport } from './ImportProgressBar';
import ImportResult from './ImportResult';
import { ImportFailed, readBooked, sendRows, type ImportReply } from './send';

const MAX_BYTES = 10 * 1024 * 1024;
const MAX_ROWS = 20_000;
type Picked = { name: string; csv: CsvFile; rows: Row[]; fileRows: number[] };
type Done = { reply: ImportReply; csv: CsvFile; name: string; module: ModuleKey };

/** 匯入：選檔案 → 自動認出是什麼資料 → 對應欄位 → 看會新增幾筆 → 匯入 → 結果。送出以前都不會改到帳。 */
export function ImportPanel({ ledgerId }: { ledgerId: string }) {
  const { t } = useT();
  const { ledgers } = useActiveLedger();
  const [hidden] = useHideAmounts();
  const ledger = ledgers.find(({ id }) => id === ledgerId);
  const key = referenceKey(useCurrentUser().user?.id, ledgerId);
  const { reference, failed } = useReferenceLoad(key);

  const [picked, setPicked] = useState<Picked | null>(null);
  const [moduleKey, setModuleKey] = useState<ModuleKey>('transactions');
  const [mapping, setMapping] = useState<Mapping>({});
  const [mappingOpen, setMappingOpen] = useState(false);
  const [booked, setBooked] = useState<{ of: Row[]; items: Known['transactions'] } | null>(null);
  const [sending, setSending] = useState(false);
  const [failure, setFailure] = useState('');
  const [done, setDone] = useState<Done | null>(null);
  const [dragging, setDragging] = useState(false);
  const input = useRef<HTMLInputElement>(null);
  const result = useRef<HTMLHeadingElement>(null);
  const turn = useRef(0);
  useLeaveWarning(sending);
  const running = useRunningImport(ledgerId, sending);

  const module = moduleOf(moduleKey);
  const missing = picked ? missingFields(module, mapping) : [];
  const ready = !!picked && missing.length === 0;
  const sent = useMemo(() => (picked && ready ? mapRows(module, picked.rows, mapping) : []), [picked, ready, module, mapping]);
  // 重複的只能和帳上現在的比。還沒讀到時先不寫略過幾筆，送出後伺服器一樣會檢查。
  useEffect(() => {
    if (!sent.length || moduleKey !== 'transactions') return;
    let active = true;
    const dates = sent.map((row) => validDate(read(module, row, 'date'))).filter(Boolean);
    readBooked(dates, ledgerId).then((items) => { if (active) setBooked({ of: sent, items }); }, () => { if (active) setBooked({ of: sent, items: null }); });
    return () => { active = false; };
  }, [sent, module, moduleKey, ledgerId]);
  const counting = moduleKey === 'transactions' ? booked?.of !== sent : !reference && !failed && (moduleKey === 'accounts' || moduleKey === 'categories');
  const known = moduleKey === 'transactions' ? booked?.of === sent && !!booked.items && !!reference : !module.key.startsWith('stock') && !!reference;
  const checked = useMemo(() => {
    if (!picked || !sent.length) return null;
    const found = withFileRows(checkRows(module, sent, { accounts: reference?.accounts ?? [], categories: reference?.categories ?? [], transactions: booked?.of === sent ? booked.items : null }), picked.fileRows, picked.csv.extra);
    // 不知道現在有哪些帳戶和分類時，每一個都會像是新的，不能說會新增。
    return reference ? found : { ...found, accounts: [], categories: [] };
  }, [picked, sent, module, reference, booked]);
  // 不會匯入的欄位要說出來。股票的檔案有些欄位這裡沒列，但伺服器會用（例如交易 ID），不能說不會匯入。
  const unused = useMemo(() => {
    if (!picked) return [];
    const using = new Set([...Object.values(mapping), ...module.fields.flatMap((field) => field.names)]);
    return picked.csv.names.filter((name) => !using.has(name) && (!module.key.startsWith('stock') || picked.csv.renamed.includes(name)));
  }, [picked, mapping, module]);

  function start(rows: Picked, kind: ModuleKey) {
    const next = guessMapping(moduleOf(kind), rows.csv.names);
    setModuleKey(kind);
    setMapping(next);
    setMappingOpen(missingFields(moduleOf(kind), next).length > 0);
  }
  async function choose(file: File | undefined) {
    if (!file || sending) return;
    const mine = ++turn.current;
    setFailure('');
    setDone(null);
    setPicked(null);
    if (file.size > MAX_BYTES) { setFailure(t('features.dataTransfer.messages.importTooLarge')); return; }
    try {
      const csv = readCsv(await readTextFile(file));
      if (mine !== turn.current) return;
      // 引號沒有關好時，後面幾列已經併成一格，分不清楚有幾筆，不能只匯入一部分還說成功。
      if (csv.broken) { setFailure(t('ui.transfer.import.openQuote', { row: csv.broken })); return; }
      const { rows, fileRows } = sendable(csv);
      if (!rows.length) { setFailure(t('ui.transfer.import.empty')); return; }
      if (rows.length > MAX_ROWS) { setFailure(t('features.dataTransfer.messages.importTooLarge')); return; }
      const next = { name: file.name, csv, rows, fileRows };
      setPicked(next);
      start(next, guessModule(csv.names));
    } catch {
      if (mine === turn.current) setFailure(t('ui.transfer.import.unreadable'));
    }
  }

  async function send() {
    if (!picked || !ready || sending) return;
    setSending(true);
    setFailure('');
    try {
      const reply = await sendRows(module, sent, ledgerId);
      setDone({ reply: replyWithFileRows(reply, picked.fileRows, picked.csv.extra, t('ui.transfer.problem.extra')), csv: picked.csv, name: picked.name, module: moduleKey });
      setPicked(null);
      requestAnimationFrame(() => result.current?.focus({ preventScroll: true }));
    } catch (error) {
      const failed = error instanceof ImportFailed ? error : new ImportFailed('features.dataTransfer.messages.importFailed');
      setFailure(failed.message || t(failed.words));
    } finally {
      setSending(false);
      // 失敗時也可能已經寫入（沒收到回應），一樣重讀。
      notifyDataChanged(REFERENCE_SCOPE);
      announceTransactionsChanged();
    }
  }

  const elsewhere = running && !sending;
  return (
    <Card aria-labelledby="transfer-import" className="grid grid-cols-1 gap-5">
      <div>
        <h2 id="transfer-import" className="type-section">{t('ui.transfer.import.title')}</h2>
        <p className="type-body mt-1 text-text2">{t('ui.transfer.import.hint')}</p>
      </div>
      {elsewhere && <ImportProgressBar progress={running} elsewhere />}
      <div>
        <div
          className="tr-drop" data-dragging={dragging || undefined} data-picked={picked ? '' : undefined}
          onDragOver={(event) => { event.preventDefault(); setDragging(true); }} onDragLeave={() => setDragging(false)}
          onDrop={(event) => { event.preventDefault(); setDragging(false); void choose(event.dataTransfer.files[0]); }}
        >
          {picked && <FileSpreadsheet aria-hidden="true" strokeWidth={1.75} className="size-5 shrink-0 text-text2" />}
          {picked && <p className="min-w-0 flex-1 basis-32 [overflow-wrap:anywhere]"><span className="type-row block">{picked.name}</span><span className="type-sub block text-text2">{t('ui.transfer.import.rows', { count: picked.csv.rows.length })}</span></p>}
          <Button type="button" variant={picked ? 'ghost' : 'outline'} disabled={sending} aria-describedby="transfer-import-file" onClick={() => input.current?.click()}>
            {!picked && <Upload aria-hidden="true" strokeWidth={1.75} />}{t(picked ? 'ui.transfer.import.change' : done ? 'ui.transfer.import.another' : 'ui.transfer.import.choose')}
          </Button>
          {/* 選完就清空，再選同一個檔案才會有反應。 */}
          <input ref={input} type="file" accept=".csv,.txt,.tsv,text/csv" className="sr-only" tabIndex={-1} aria-label={t('ui.transfer.import.choose')} disabled={sending} onChange={(event) => { const file = event.target.files?.[0]; event.target.value = ''; void choose(file); }} />
        </div>
        <p id="transfer-import-file" className="type-sub mt-1.5 text-text2">{t('ui.transfer.import.fileHint')}</p>
      </div>
      {!picked && !done && (
        <Disclosure title={t('ui.transfer.import.columnsTitle')}>
          <dl className="grid grid-cols-1 gap-3">
            {MODULES.map(({ key: name, fields }) => (
              <div key={name}>
                <dt className="type-row">{t(`features.dataTransfer.modules.${name}`)}</dt>
                <dd className="type-body text-text2">{fields.map((field) => `${field.names[0]}${field.required ? t('ui.transfer.import.must') : ''}`).join('、')}</dd>
              </div>
            ))}
          </dl>
          <p className="type-sub mt-3 text-text2">{t('ui.transfer.import.columnsHint')}</p>
        </Disclosure>
      )}

      {picked && (
        <>
          <SelectField
            label={t('ui.transfer.import.kind')} value={moduleKey} disabled={sending} hint={t('ui.transfer.import.kindHint')} className="max-w-md"
            onChange={(event) => { setFailure(''); start(picked, event.target.value as ModuleKey); }}
            options={MODULES.map(({ key: value }) => ({ value, label: t(`features.dataTransfer.modules.${value}`) }))}
          />
          {missing.length > 0 && <Note tone="warn" role="status">{t('ui.transfer.map.missing', { names: missing.map((field) => `「${field.names[0]}」`).join('') })}</Note>}
          {picked.csv.renamed.length > 0 && (
            <Note title={t('ui.transfer.map.renamed')}>
              <ul className="grid grid-cols-1 gap-1">{picked.csv.renamed.map((name) => <li key={name}>{t('ui.transfer.map.renamedAs', { name, text: hidden ? '•••••' : picked.rows.map((row) => row[name]).find(Boolean)?.slice(0, 40) ?? '' })}</li>)}</ul>
            </Note>
          )}
          <Disclosure open={mappingOpen} onToggle={(event) => setMappingOpen(event.currentTarget.open)} title={t('ui.transfer.map.title')} hint={missing.length ? undefined : t('ui.transfer.map.count', { count: Object.values(mapping).filter(Boolean).length })}>
            <MappingFields module={module} headers={picked.csv.names} sample={picked.rows} mapping={mapping} locked={sending} onChange={(next) => { setMapping(next); setFailure(''); }} />
          </Disclosure>
          {ready && checked && <ImportPreview module={module} rows={sent} checked={checked} counting={counting} known={known} short={picked.csv.short} unused={unused} />}
          {sending && <ImportProgressBar progress={running} total={sent.length} silent={!module.progress} />}
        </>
      )}
      {failure && <div role="alert" className="type-body rounded-control bg-danger-soft px-3.5 py-3 text-text forced-colors:border">{failure}</div>}
      {picked && (
        <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
          <Button type="button" loading={sending} disabled={!ready || !!elsewhere || counting} variant={checked?.fresh === 0 ? 'outline' : 'default'} className="max-tablet:w-full" onClick={() => void send()}>
            {checked && !counting && checked.fresh > 0 ? t('ui.transfer.import.go', { count: checked.fresh }) : t(checked && !counting ? 'ui.transfer.import.goAnyway' : 'ui.transfer.import.goPlain')}
          </Button>
          {!sending && <p className="type-sub min-w-0 flex-1 basis-56 text-text2">{t(ledger?.isShared ? 'ui.transfer.import.intoShared' : 'ui.transfer.import.into', { ledger: ledger?.isShared ? ledger.name : t('ledger.personal') })}</p>}
        </div>
      )}
      {done && <ImportResult key={done.name + done.reply.imported} heading={result} reply={done.reply} csv={done.csv} name={done.name} module={done.module} />}
    </Card>
  );
}
