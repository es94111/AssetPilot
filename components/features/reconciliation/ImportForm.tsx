'use client';

import { FileText, Upload } from 'lucide-react';
import { useCallback, useEffect, useMemo, useRef, useState, type FormEvent } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import Disclosure from '@/components/ui/Disclosure';
import { SelectField } from '@/components/ui/Field';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useApiData } from '@/hooks/useApiData';
import { apiGet, ApiResponseError } from '@/lib/clientApi';
import { useHideAmounts } from '@/lib/displayPreferences';
import { detectReconciliationFormat, RECONCILIATION_ACCEPT_EXTENSIONS } from '@/lib/reconciliationUi';
import { readTextFile } from '@/lib/textFile';
import { isUncertain, NotSent, settle } from '../accounts/save';
import { Note } from '../data-transfer/Note';
import { isUnsure } from '../data-transfer/reply';
import { FormatFields } from './FormatFields';
import { bodySize, countOfx, MAX_BODY, MAX_ROWS, megabytes } from './limits';
import { Preview } from './Preview';
import { BadRows, sendStatement } from './send';
import { checkSettings, fitProfile, guessSettings, headersOf, knownProfile, originalLine, prepare, readStatement, splitRows, type Settings } from './statement';
import type { AccountOption, SavedProfile, Session } from './types';
import { saveProgress } from './useMarks';

/** 伺服器最多收 10 MB。先擋下來，才不會傳了半天才被拒絕。 */
const MAX_BYTES = 10 * 1024 * 1024;
const ALL = 'all';
type Picked = { name: string; text: string; format: 'ofx' | 'csv' };
const loadProfiles = (): Promise<{ profiles: SavedProfile[] }> => apiGet('/api/reconciliation/profiles');

export function ImportForm({ ledgerId, today, accounts, accountsFailed, onRetryAccounts, firstAccount, onDone, onUnsure }: {
  ledgerId: string; today: string; accounts: AccountOption[] | null; accountsFailed: boolean; onRetryAccounts: () => void; firstAccount: string; onDone: (sessionId: string) => void;
  /** 不確定有沒有比對完成，重讀下面的歷次對帳讓人自己看。 */
  onUnsure: () => void;
}) {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  const profiles = useApiData(loadProfiles);
  const [accountId, setAccountId] = useState(firstAccount);
  const [picked, setPicked] = useState<Picked | null>(null);
  /** 存好的或手動改過的格式。沒有時照檔案內容猜。 */
  const [own, setOwn] = useState<Settings | null>(null);
  /** 用哪一個存好的格式。手動改了任何一格就不算了。 */
  const [profileId, setProfileId] = useState('');
  const [adjusting, setAdjusting] = useState(false);
  const [skipBad, setSkipBad] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<{ field: 'file' | 'account' | 'form'; text: string } | null>(null);
  const [badRows, setBadRows] = useState<BadRows | null>(null);
  const [dragging, setDragging] = useState(false);
  const input = useRef<HTMLInputElement>(null);
  const account = accounts?.find(({ id }) => id === accountId);
  // 連結帶來的帳戶已經刪掉或不在這一本帳本時，不能默默送出。
  const chosen = accountId === ALL || account ? accountId : '';
  useEffect(() => { if (firstAccount && accounts && !account && accountId === firstAccount) setAccountId(''); }, [accounts, account, accountId, firstAccount]);

  const isCard = account?.category === 'credit_card';
  // 先選檔案、後選信用卡時，正負號會照信用卡重新判斷。
  const guess = useMemo(() => (picked?.format === 'csv' ? guessSettings(picked.text, isCard) : null), [picked, isCard]);
  const settings = own ?? guess;
  const rows = useMemo(() => (picked?.format === 'csv' && settings ? splitRows(picked.text, settings.delimiter) : []), [picked, settings]);
  const headers = useMemo(() => (settings ? headersOf(rows, settings) : []), [rows, settings]);
  const issue = settings && picked?.format === 'csv' ? checkSettings(settings, headers) : null;
  const read = useMemo(() => (settings && !issue ? readStatement(rows, settings) : []), [rows, settings, issue]);
  /** 引號沒有關好的第一列，沒有時是 0。 */
  const openQuote = rows.findIndex((row) => row.broken) + 1;
  const bad = useMemo(() => read.filter((row) => row.problem), [read]);
  const good = read.length - bad.length;
  const total = useMemo(() => (picked?.format === 'ofx' ? countOfx(picked.text) : good), [picked, good]);
  const tooMany = total > MAX_ROWS;

  const change = useCallback((next: Settings) => { setOwn(next); setProfileId(''); setSkipBad(false); setBadRows(null); setError(null); }, []);
  const applyProfile = useCallback((id: string) => {
    const saved = profiles.data?.profiles.find((profile) => profile.id === id);
    if (saved?.profile && picked) { change(fitProfile(saved.profile, picked.text)); setProfileId(id); }
  }, [profiles.data, picked, change]);

  /** 剛存好的格式是確認過的，之後選了信用卡也不再自動改正負號。刪掉時 id 是空的。 */
  const keepSaved = (id: string) => { if (id) setOwn(settings); setProfileId(id); };

  async function choose(file: File | undefined) {
    if (!file || saving) return;
    setError(null);
    setBadRows(null);
    setSkipBad(false);
    if (file.size > MAX_BYTES) { setError({ field: 'file', text: t('ui.reconcile.import.tooLarge') }); return; }
    let text: string;
    try { text = await readTextFile(file); } catch { setError({ field: 'file', text: t('ui.reconcile.import.unreadable') }); return; }
    if (!text.trim()) { setError({ field: 'file', text: t('ui.reconcile.import.emptyFile') }); return; }
    const format = detectReconciliationFormat(file.name);
    setPicked({ name: file.name, text, format });
    setProfileId('');
    setOwn(null);
    if (format === 'ofx') { setAdjusting(false); return; }
    const known = knownProfile(profiles.data?.profiles ?? [], text);
    const saved = known?.profile ? fitProfile(known.profile, text) : null, next = saved ?? guessSettings(text, isCard);
    const all = splitRows(text, next.delimiter);
    const unsure = !!checkSettings(next, headersOf(all, next)) || !readStatement(all, next).some((row) => !row.problem);
    setOwn(saved);
    setProfileId(known?.id ?? '');
    setAdjusting(unsure);
  }

  async function compare(event: FormEvent) {
    event.preventDefault();
    if (saving) return;
    if (!picked) { setError({ field: 'file', text: t('ui.reconcile.import.needFile') }); return; }
    if (!chosen) { setError({ field: 'account', text: t('ui.reconcile.import.needAccount') }); return; }
    if (openQuote || tooMany) return;
    if (issue) { setAdjusting(true); return; }
    if (picked.format === 'csv' && (good === 0 || (bad.length > 0 && !skipBad))) return;
    setError(null);
    setBadRows(null);
    const ready = settings && picked.format === 'csv' ? prepare(picked.text, rows, settings, read) : null;
    const body = {
      format: picked.format, content: ready?.content ?? picked.text, filename: picked.name,
      ...(chosen !== ALL && { accountId: chosen }), ...(ready && { profile: ready.profile }),
      sourceKind: isCard ? 'credit_card' : 'bank',
    };
    // 伺服器收不下的先擋，才不會傳了半天才被拒絕。
    const size = bodySize(body);
    if (size > MAX_BODY) { setError({ field: 'form', text: t('ui.reconcile.import.tooBig', { size: megabytes(size), max: megabytes(MAX_BODY) }) }); return; }
    setSaving(true);
    // 先記下已經有哪些紀錄。沒收到回應時，只有這次才多出來的才可能是這次的結果。讀不到就不猜。
    const list = () => apiGet('/api/reconciliation/sessions?limit=20').then(({ sessions }: { sessions: Session[] }) => sessions, () => null);
    const before = await list();
    try {
      const id = await sendStatement(body, ledgerId);
      if (ready?.lines.length) saveProgress(ledgerId, id, { lines: ready.lines });
      onDone(id);
    } catch (failure) {
      if (failure instanceof BadRows) setBadRows(ready?.lines.length ? new BadRows(failure.message, failure.rows.map((row) => ({ ...row, line: row.line && originalLine(ready.lines, row.line) }))) : failure);
      else if (failure instanceof NotSent) setError({ field: 'form', text: t('ui.reconcile.import.offline') });
      else if (isUncertain(failure)) {
        // 沒收到回應時可能已經比對好了。先去歷次紀錄找，找到就直接打開，不必再送一次。
        await settle();
        const seen = new Set(before?.map(({ id }) => id));
        for (const { id, filename } of (before && await list()) || []) {
          if (seen.has(id) || filename !== picked.name) continue;
          // 清單沒有寫是哪個帳戶，要打開來看。
          const found: { session: Session } | null = await apiGet(`/api/reconciliation/sessions/${encodeURIComponent(id)}`).catch(() => null);
          if (!found || (found.session.accountId || ALL) !== chosen) continue;
          if (ready?.lines.length) saveProgress(ledgerId, id, { lines: ready.lines });
          onDone(id);
          return;
        }
        onUnsure();
        setError({ field: 'form', text: t(isUnsure(failure) ? 'ui.reconcile.import.noReply' : 'ui.reconcile.import.failed') });
      } else setError({ field: 'form', text: failure instanceof ApiResponseError ? failure.message : t('ui.reconcile.import.failed') });
      setSaving(false);
    }
  }

  const foreign = account && (account.currency ?? 'TWD') !== 'TWD';
  // 帳戶清單還沒讀好就送，會說「選擇帳戶」，清單一來卻又顯示已經選好了。
  const blocked = !accounts || tooMany || picked?.format === 'csv' && (openQuote > 0 || !!issue || good === 0 || (bad.length > 0 && !skipBad));
  return (
    <form onSubmit={compare} noValidate>
      <Card aria-labelledby="reconcile-import" className="grid grid-cols-1 gap-5">
        <div>
          <h2 id="reconcile-import" className="type-section">{t('ui.reconcile.import.title')}</h2>
          <p className="type-body mt-1 text-text2">{t('ui.reconcile.import.hint')}</p>
        </div>
        <div className="grid items-start gap-5 desktop:grid-cols-2">
          <div>
            <p id="reconcile-file-label" className="mb-1.5 text-sm leading-5 font-semibold">{t('ui.reconcile.import.file')}</p>
            <div
              className="rec-drop" data-dragging={dragging || undefined} data-picked={picked ? '' : undefined}
              onDragOver={(event) => { event.preventDefault(); setDragging(true); }} onDragLeave={() => setDragging(false)}
              onDrop={(event) => { event.preventDefault(); setDragging(false); void choose(event.dataTransfer.files[0]); }}
            >
              {picked && <FileText aria-hidden="true" strokeWidth={1.75} className="size-5 shrink-0 text-text2" />}
              {picked && <p className="type-row min-w-0 flex-1 basis-32 [overflow-wrap:anywhere]">{picked.name}</p>}
              <Button type="button" variant={picked ? 'ghost' : 'outline'} disabled={saving} aria-describedby={error?.field === 'file' ? 'reconcile-file-error' : 'reconcile-file-hint'} onClick={() => input.current?.click()}>
                {!picked && <Upload aria-hidden="true" strokeWidth={1.75} />}{t(picked ? 'ui.reconcile.import.change' : 'ui.reconcile.import.choose')}
              </Button>
              <input
                ref={input} type="file" accept={RECONCILIATION_ACCEPT_EXTENSIONS} className="sr-only" tabIndex={-1} aria-labelledby="reconcile-file-label" disabled={saving}
                onChange={(event) => { const file = event.target.files?.[0]; event.target.value = ''; void choose(file); }}
              />
            </div>
            {error?.field === 'file' ? <p id="reconcile-file-error" role="alert" className="type-sub mt-1.5 font-medium text-danger">{error.text}</p>
              : <p id="reconcile-file-hint" className="type-sub mt-1.5 text-text2">{t('ui.reconcile.import.fileHint')}</p>}
          </div>
          {accountsFailed ? <Note tone="warn" action={<Button type="button" variant="outline" onClick={onRetryAccounts}>{t('ui.core.tryAgain')}</Button>}>{t('ui.reconcile.import.accountsFailed')}</Note>
            : !accounts ? <Loading><Skeleton className="mt-6 h-11 w-full" /></Loading> : (
              <SelectField
                label={t('ui.reconcile.import.account')} value={chosen} disabled={saving} error={error?.field === 'account' ? error.text : undefined}
                hint={chosen === ALL ? t('ui.reconcile.import.allHint') : foreign ? t('ui.reconcile.import.foreignHint') : undefined}
                onChange={(event) => { setAccountId(event.target.value); setError(null); }}
              >
                <option value="" disabled>{t('ui.reconcile.import.pickAccount')}</option>
                {accounts.map(({ id, name }) => <option key={id} value={id}>{name}</option>)}
                <option value={ALL}>{t('ui.reconcile.import.allAccounts')}</option>
              </SelectField>
            )}
        </div>

        {picked?.format === 'csv' && settings && (
          <>
            {openQuote > 0 && <Note tone="bad" role="alert">{t('ui.reconcile.preview.openQuote', { line: openQuote })}</Note>}
            {!issue && !openQuote && <Preview rows={read} today={today} />}
            {!issue && !openQuote && good === 0 && <Note tone="warn" role="status" title={t('ui.reconcile.preview.noneTitle')}>{t('ui.reconcile.preview.noneHint')}</Note>}
            {!issue && !openQuote && good > 0 && bad.length > 0 && (
              <Note tone="warn" title={t('ui.reconcile.preview.badTitle', { count: bad.length })}>
                <p>{t('ui.reconcile.preview.badHint')}</p>
                <ul className="mt-2 grid grid-cols-1 gap-1">
                  {bad.slice(0, 5).map((row) => <li key={row.line} className="type-sub line-clamp-2">{t(`ui.reconcile.preview.${row.problem === 'date' ? 'badDate' : row.problem === 'extra' ? 'badExtra' : 'badAmount'}`, { line: row.line })}{row.raw && ` ${hidden ? row.raw.replace(/\d[\d,.]*/g, '•••••') : row.raw}`}</li>)}
                  {bad.length > 5 && <li className="type-sub">{t('ui.reconcile.preview.badMore', { count: bad.length - 5 })}</li>}
                </ul>
                <label className="rec-check text-text"><input type="checkbox" checked={skipBad} disabled={saving} onChange={(event) => setSkipBad(event.target.checked)} />{t('ui.reconcile.preview.skipBad', { count: bad.length })}</label>
              </Note>
            )}
            <Disclosure
              open={adjusting} onToggle={(event) => setAdjusting(event.currentTarget.open)} title={t('ui.reconcile.format.title')}
              hint={profileId ? t('ui.reconcile.format.using', { name: profiles.data?.profiles.find(({ id }) => id === profileId)?.name ?? '' }) : undefined}
            >
              <FormatFields settings={settings} headers={headers} issue={issue} locked={saving} profiles={profiles} profileId={profileId} ledgerId={ledgerId} onChange={change} onApply={applyProfile} onSaved={keepSaved} />
            </Disclosure>
          </>
        )}
        {picked?.format === 'ofx' && <Note>{t('ui.reconcile.import.ofx')}</Note>}
        {tooMany && <Note tone="bad" role="alert">{t('ui.reconcile.import.tooMany', { count: total.toLocaleString('en-US'), max: MAX_ROWS.toLocaleString('en-US') })}</Note>}
        {badRows && (
          <Note tone="bad" role="alert" title={badRows.message}>
            <ul className="mt-1 grid grid-cols-1 gap-1">{badRows.rows.slice(0, 20).map((row, index) => <li key={index} className="type-sub">{t('features.reconciliation.messages.rowError', { line: row.line ?? '?', reason: row.reason ?? '' })}</li>)}</ul>
          </Note>
        )}
        {error?.field === 'form' && <Note tone="bad" role="alert">{error.text}</Note>}
        <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
          <Button type="submit" loading={saving} disabled={blocked} className="max-tablet:w-full">{t('ui.reconcile.import.compare')}</Button>
          <p role="status" className="type-sub text-text2">{t(saving ? 'ui.reconcile.import.working' : 'ui.reconcile.import.safe')}</p>
        </div>
      </Card>
    </form>
  );
}
