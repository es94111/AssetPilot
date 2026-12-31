'use client';

import { createContext, useCallback, useContext, useEffect, useId, useRef, useState, type ReactNode } from 'react';
import { BookOpen, ChevronDown, ChevronsUpDown, Users } from 'lucide-react';
import { usePathname } from 'next/navigation';
import { useT } from '@/components/i18n/I18nProvider';
import {
  ACTIVE_LEDGER_STORAGE_KEY, LEDGER_CHANGED_EVENT, apiGet, getActiveLedgerId, setActiveLedgerId,
} from '@/lib/clientApi';
import { isValidIanaTimezone } from '@/lib/userTime';
import { plainNames } from './invites/model';

type LedgerOption = {
  id: string;
  name: string;
  isShared: boolean;
  isPersonal: boolean;
  role: 'owner' | 'editor' | 'viewer';
  /** 此帳本計算日期所用的時區：共享帳本用帳本設定，個人帳本用使用者設定。 */
  timezone: string;
};

type ActiveLedgerContextValue = {
  ledgers: LedgerOption[];
  activeId: string;
  /** 帳本清單載入前是空字串。 */
  timezone: string;
  /** 清單從未載入成功時的錯誤；已有清單後的重新載入失敗會沿用舊清單。 */
  error: unknown;
  retry: () => void;
  canWrite: boolean;
  readOnly: boolean;
  selectLedger: (id: string) => void;
  /** 換到這一本，打開它的首頁。剛加入的還不在清單裡，所以不檢查。瀏覽器不給存、換不過去時回傳 false。 */
  openLedger: (id: string) => boolean;
};

const ActiveLedgerContext = createContext<ActiveLedgerContextValue>({
  ledgers: [], activeId: '', timezone: '', error: null, retry: () => {}, canWrite: false, readOnly: false, selectLedger: () => {}, openLedger: () => false,
});

export function useActiveLedger() {
  return useContext(ActiveLedgerContext);
}

const FRESH_MS = 60_000;

export function ActiveLedgerProvider({ children }: { children: ReactNode }) {
  const [ledgers, setLedgers] = useState<LedgerOption[]>([]);
  const [activeId, setActiveId] = useState('');
  const [error, setError] = useState<unknown>(null);
  const [attempt, setAttempt] = useState(0);
  const retry = useCallback(() => setAttempt(value => value + 1), []);

  // 別人可能改了權限或邀請加入新的帳本，換頁時隔一陣子重讀一次。讀到以前照原本的用。
  const pathname = usePathname();
  const readAt = useRef(0);
  useEffect(() => {
    if (readAt.current && Date.now() - readAt.current > FRESH_MS) retry();
  }, [pathname, retry]);

  useEffect(() => {
    let mounted = true;
    let request = 0;
    let restoringSelection = false;

    async function load() {
      const current = ++request;
      setError(null);
      try {
        const reply = await apiGet('/api/ledgers') as LedgerOption[];
        if (!mounted || current !== request || !Array.isArray(reply)) return;
        const rows = reply.map(plainNames);
        const stored = getActiveLedgerId();
        const selected = rows.find(ledger => ledger.id === stored)
          ?? rows.find(ledger => ledger.isPersonal)
          ?? rows[0];
        readAt.current = Date.now();
        setLedgers(old => JSON.stringify(old) === JSON.stringify(rows) ? old : rows);
        setActiveId(selected?.id ?? '');
        if (!selected) return;

        const currentCookie = document.cookie.split('; ').find(item => item.startsWith('activeLedgerId='));
        if (stored === selected.id && currentCookie === `activeLedgerId=${encodeURIComponent(selected.id)}`) return;
        restoringSelection = true;
        try {
          setActiveLedgerId(selected.id);
          // 原本選的帳本已失效，各頁剛才是用它查詢，要重新載入。
          if (stored && stored !== selected.id) window.location.reload();
        } finally {
          restoringSelection = false;
        }
      } catch (loadError) {
        // Retain the already loaded ledger when the connection drops.
        if (mounted && current === request) setError(loadError);
      }
    }

    function onLedgerChange() {
      if (restoringSelection) return;
      setActiveId(getActiveLedgerId());
      void load();
    }
    function onStorage(event: StorageEvent) {
      if (event.key === ACTIVE_LEDGER_STORAGE_KEY) window.location.reload();
    }

    void load();
    window.addEventListener(LEDGER_CHANGED_EVENT, onLedgerChange);
    window.addEventListener('storage', onStorage);
    window.addEventListener('online', onLedgerChange);
    return () => {
      mounted = false;
      window.removeEventListener(LEDGER_CHANGED_EVENT, onLedgerChange);
      window.removeEventListener('storage', onStorage);
      window.removeEventListener('online', onLedgerChange);
    };
  }, [attempt]);

  const active = ledgers.find(ledger => ledger.id === activeId);
  function selectLedger(id: string) {
    if (!id || id === activeId || !ledgers.some(ledger => ledger.id === id)) return;
    try {
      setActiveLedgerId(id);
      window.location.reload();
    } catch {
      // A blocked storage operation leaves the current ledger selected.
    }
  }
  function openLedger(id: string) {
    try {
      setActiveLedgerId(id);
    } catch {
      return false;
    }
    window.location.assign('/dashboard');
    return true;
  }

  return (
    <ActiveLedgerContext.Provider value={{
      ledgers, activeId, selectLedger, openLedger, retry,
      timezone: isValidIanaTimezone(active?.timezone ?? '') ? active!.timezone : active ? 'Asia/Taipei' : '',
      error: ledgers.length === 0 ? error : null,
      canWrite: !!active && active.role !== 'viewer', readOnly: active?.role === 'viewer',
    }}>
      {children}
    </ActiveLedgerContext.Provider>
  );
}

/** 選單是系統原生的 select，蓋在自己畫的外觀上：手機會用系統的選擇器，鍵盤與報讀也不必另外處理。 */
export default function LedgerSwitcher({ place }: { place: 'side' | 'bar' }) {
  const { t } = useT();
  const { ledgers, activeId, selectLedger } = useActiveLedger();
  const tagId = useId();
  const label = t('ledger.activeLedger');
  const active = ledgers.find(ledger => ledger.id === activeId);
  const nameOf = (ledger: LedgerOption) => ledger.isShared ? ledger.name : t('ledger.personal');
  const name = active && nameOf(active);
  const readOnly = active?.role === 'viewer';
  const Icon = active?.isShared ? Users : BookOpen;
  const Arrow = place === 'side' ? ChevronsUpDown : ChevronDown;

  return (
    <div className="ledger-switch" data-place={place} title={name}>
      {place === 'side' && <Icon size={20} strokeWidth={1.75} aria-hidden="true" />}
      <span className="ledger-text">
        <span className="ledger-name" aria-hidden="true">{name}</span>
        {readOnly && <span className="ledger-tag" id={tagId}>{t('ui.shell.readOnly')}</span>}
      </span>
      <Arrow size={place === 'side' ? 16 : 18} strokeWidth={1.75} className="ledger-arrow" aria-hidden="true" />
      <select
        aria-label={label}
        aria-describedby={readOnly ? tagId : undefined}
        value={activeId}
        onChange={event => selectLedger(event.target.value)}
        disabled={ledgers.length === 0}
      >
        {ledgers.length === 0 && <option value="">{t('features.common.unspecified')}</option>}
        {ledgers.map(ledger => <option key={ledger.id} value={ledger.id}>{nameOf(ledger)}</option>)}
      </select>
    </div>
  );
}
