'use client';

import { BookOpen, Eye, EyeOff, Moon, Palette, Plus, Search, SlidersHorizontal, Sun, X } from 'lucide-react';
import { useRouter } from 'next/navigation';
import { useId, useLayoutEffect, useMemo, useRef, useState, type KeyboardEvent, type RefObject } from 'react';
import { Dialog, DialogContent, DialogTitle } from '@/components/ui/dialog';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { useTheme } from '@/hooks/useTheme';
import { useGainColor, useHideAmounts } from '@/lib/displayPreferences';
import { TRANSACTIONS_PATH } from '@/lib/transactionsQuickAdd';
import { pageIcon, type NavIcon } from './navIcons';
import { movesByHand } from './routeMotion';
import { pageEntries, readRecent, rememberRecent, searchEntries, type SearchEntry } from './searchIndex';
import { useIsDark, useShell } from './ShellContext';
import { useIsAdmin } from './useIsAdmin';

type Command = SearchEntry & { icon: NavIcon; run?: () => void };
type Group = { id: string; title: string; items: Command[] };

const EMPTY_PAGES = ['/finance/transactions', '/finance/accounts', '/stocks/portfolio', '/finance/budget', '/finance/reports'];
/** 每組最多幾筆。設定比較多，一次看得完最重要。 */
const LIMIT = 6;

/** 搜尋面板的外殼。內容在打開後才掛載，平常不佔用任何計算。 */
export default function SearchPanel({ open, onClose }: { open: boolean; onClose: () => void }) {
  const { t } = useT();
  const input = useRef<HTMLInputElement>(null);
  // 關閉的動畫還沒結束就又打開時，內容不會重新掛載。換一個 key，才不會留著上次打的字。
  const [round, setRound] = useState({ open, count: 0, instant: false });
  if (round.open !== open) setRound({ open, count: round.count + (open ? 1 : 0), instant: !movesByHand() });
  return (
    <Dialog open={open} onOpenChange={next => { if (!next) onClose(); }}>
      {/* 觸控螢幕預設不會把焦點放進輸入框，要指定。關閉後焦點會回到原本的地方。 */}
      <DialogContent className="shell-search" data-instant={round.instant || undefined} showCloseButton={false} initialFocus={input}>
        <DialogTitle className="sr-only">{t('ui.shell.search.open')}</DialogTitle>
        <SearchBody key={round.count} onClose={onClose} input={input} />
      </DialogContent>
    </Dialog>
  );
}

function useCommands(): Command[] {
  const { t } = useT();
  const { quickAdd, setPanel } = useShell();
  const { ledgers, activeId, selectLedger } = useActiveLedger();
  const { setTheme } = useTheme();
  const dark = useIsDark();
  const admin = useIsAdmin();
  const [hidden, setHidden] = useHideAmounts();
  const [gain, setGain] = useGainColor();

  // 底部導覽只有手機看得到。
  const phone = typeof window !== 'undefined' && !!document.querySelector<HTMLElement>('.shell-dock')?.offsetHeight;

  const action = (id: string, label: string, icon: NavIcon, words: string, run: () => void): Command =>
    ({ id: `action:${id}`, kind: 'action', label, icon, words, run });
  return [
    action('add', t('ui.shell.add'), Plus, '記帳 新增交易 新增 支出 收入 轉帳 花費 add', () => quickAdd()),
    action('amounts', t(hidden ? 'ui.shell.search.showAmounts' : 'ui.shell.hideAmounts'), hidden ? Eye : EyeOff, '隱藏金額 顯示金額 遮住 隱私 眼睛', () => setHidden(!hidden)),
    action('theme', t(dark ? 'ui.shell.search.toLight' : 'ui.shell.search.toDark'), dark ? Sun : Moon, '深色 淺色 暗色 亮色 夜間 日夜 主題 外觀 dark light theme', () => setTheme(dark ? 'light' : 'dark')),
    action('gain', t(gain === 'red' ? 'ui.shell.search.gainGreen' : 'ui.shell.search.gainRed'), Palette, '漲跌顏色 紅漲綠跌 綠漲紅跌 美股', () => setGain(gain === 'red' ? 'green' : 'red')),
    ...(phone ? [action('quickNav', t('ui.shell.quickNav.edit'), SlidersHorizontal, '自訂 底部 導覽 常用', () => setPanel('quickNav'))] : []),
    ...ledgers.filter(ledger => ledger.id !== activeId).map(ledger => {
      const name = ledger.isShared ? ledger.name : t('ledger.personal');
      return action(`ledger:${ledger.id}`, t('ui.shell.search.switchLedger', { name }), BookOpen, `切換帳本 換帳本 ${name}`, () => selectLedger(ledger.id));
    }),
    ...pageEntries(t).filter(entry => admin || !entry.admin).map(entry => ({ ...entry, icon: pageIcon(entry.path ?? '') })),
  ];
}

function SearchBody({ onClose, input }: { onClose: () => void; input: RefObject<HTMLInputElement | null> }) {
  const { t } = useT();
  const router = useRouter();
  const [query, setQuery] = useState('');
  const [selected, setSelected] = useState(0);
  const [recent] = useState(readRecent);
  const listId = useId();
  const list = useRef<HTMLDivElement>(null);
  const commands = useCommands();
  const term = query.trim();

  const groups = useMemo<Group[]>(() => {
    const byId = new Map(commands.map(item => [item.id, item]));
    const pick = (ids: readonly string[]) => ids.map(id => byId.get(id)).filter((item): item is Command => !!item);
    const kinds = (items: Command[]): Group[] => [
      { id: 'actions', title: t('ui.shell.search.actions'), items: items.filter(item => item.kind === 'action').slice(0, LIMIT) },
      { id: 'pages', title: t('ui.shell.search.pages'), items: items.filter(item => item.kind === 'page').slice(0, LIMIT) },
      { id: 'settings', title: t('ui.shell.search.settings'), items: items.filter(item => item.kind === 'setting').slice(0, LIMIT) },
    ];
    if (!term) {
      const used = pick(recent);
      const seen = new Set(used.map(item => item.id));
      return [
        { id: 'recent', title: t('ui.shell.search.recent'), items: used },
        ...kinds(pick(['action:add', 'action:amounts', 'action:theme', ...EMPTY_PAGES]).filter(item => !seen.has(item.id))),
      ].filter(group => group.items.length > 0);
    }
    const found = searchEntries(commands, term) as Command[];
    // 最符合的那一組放最前面，打「載具」時第一個就是發票。
    const sorted = kinds(found).filter(group => group.items.length > 0)
      .sort((a, b) => found.indexOf(a.items[0]) - found.indexOf(b.items[0]));
    const inTransactions: Command = {
      id: 'transactions', kind: 'action', icon: Search, label: t('ui.shell.search.inTransactions', { term }),
      path: `${TRANSACTIONS_PATH}?keyword=${encodeURIComponent(term)}`,
    };
    return [...sorted, { id: 'transactions', title: t('ui.shell.nav.transactions'), items: [inTransactions] }];
    // eslint-disable-next-line react-hooks/exhaustive-deps -- commands 每次都是新陣列，內容只跟下面幾項有關
  }, [term, recent, t, commands.map(item => item.label).join('|')]);

  const flat = groups.flatMap(group => group.items);
  const current = Math.min(selected, flat.length - 1);
  const matches = term ? flat.length - 1 : flat.length;
  const optionId = (index: number) => `${listId}-${index}`;

  useLayoutEffect(() => {
    const option = document.getElementById(`${listId}-${current}`);
    // 第一筆時捲到最上面，分組的標題才看得到。
    if (current <= 0) list.current?.scrollTo({ top: 0 });
    else option?.scrollIntoView({ block: 'nearest' });
  }, [current, listId]);

  function choose(item: Command | undefined) {
    if (!item) return;
    if (item.id !== 'transactions') rememberRecent(item.id);
    onClose();
    if (item.path) router.push(item.path);
    else item.run?.();
  }

  function onKeyDown(event: KeyboardEvent<HTMLInputElement>) {
    // 注音、倉頡選字時的 Enter、方向鍵、Esc 都是給輸入法的。Safari 在選字結束後才送出 Enter，只能靠 229 認出來。
    if (event.nativeEvent.isComposing || event.keyCode === 229) {
      event.stopPropagation();
      return;
    }
    const last = flat.length - 1;
    const move: Record<string, number> = { ArrowDown: current >= last ? 0 : current + 1, ArrowUp: current <= 0 ? last : current - 1, PageDown: Math.min(last, current + 5), PageUp: Math.max(0, current - 5) };
    if (event.key in move) {
      event.preventDefault();
      setSelected(move[event.key]);
    } else if (event.key === 'Enter') {
      event.preventDefault();
      choose(flat[current]);
    }
  }

  let index = -1;
  return (
    <>
      <div className="search-field">
        <Search size={20} strokeWidth={1.75} aria-hidden="true" />
        <input
          ref={input}
          type="text"
          role="combobox"
          aria-expanded="true"
          aria-controls={listId}
          aria-activedescendant={flat.length ? optionId(current) : undefined}
          aria-autocomplete="list"
          aria-label={t('ui.shell.search.placeholder')}
          placeholder={t('ui.shell.search.placeholder')}
          autoComplete="off"
          autoCorrect="off"
          spellCheck={false}
          enterKeyHint="go"
          value={query}
          onChange={event => { setQuery(event.target.value); setSelected(0); }}
          onKeyDown={onKeyDown}
        />
        {query && (
          <button type="button" className="shell-icon" aria-label={t('ui.shell.search.clear')} onClick={() => { setQuery(''); setSelected(0); input.current?.focus(); }}>
            <X size={18} strokeWidth={1.75} aria-hidden="true" />
          </button>
        )}
        <button type="button" className="search-cancel" onClick={onClose}>{t('ui.shell.search.cancel')}</button>
      </div>
      <div ref={list} id={listId} role="listbox" aria-label={t('ui.shell.search.open')} className="search-list">
        {term && matches === 0 && <p className="search-none">{t('ui.shell.search.none', { term })}</p>}
        {groups.map(group => (
          <div key={group.id} role="group" aria-labelledby={`${listId}-${group.id}`}>
            <p id={`${listId}-${group.id}`} className="search-group">{group.title}</p>
            {group.items.map(item => {
              index += 1;
              const at = index;
              const Icon = item.icon;
              return (
                <div
                  key={item.id}
                  id={optionId(at)}
                  role="option"
                  aria-selected={at === current}
                  className="search-option"
                  // 焦點留在輸入框，手機鍵盤才不會收起來又打開。
                  onMouseDown={event => event.preventDefault()}
                  onMouseMove={() => { if (at !== current) setSelected(at); }}
                  onClick={() => choose(item)}
                >
                  <Icon size={20} strokeWidth={1.75} aria-hidden="true" />
                  <span>{item.label}</span>
                  {item.hint && <small>{item.hint}</small>}
                </div>
              );
            })}
          </div>
        ))}
      </div>
      <p className="search-foot" aria-hidden="true">{t('ui.shell.search.keys')}</p>
      <p className="sr-only" role="status">{term ? (matches ? t('ui.shell.search.count', { count: matches }) : t('ui.shell.search.none', { term })) : ''}</p>
    </>
  );
}
