'use client';

import { Bell, Eye, EyeOff, Plus, Search } from 'lucide-react';
import { useEffect } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import LedgerSwitcher, { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useHideAmounts } from '@/lib/displayPreferences';
import { useShell } from './ShellContext';
import TodoPanel from './TodoPanel';
import { useTodo } from './useTodo';

/** 已經有視窗打開。正在收起的不算，否則剛關掉就按快速鍵會沒有反應。 */
const hasOpenDialog = () => !!document.querySelector(':is([role="dialog"], [role="alertdialog"])[data-open], dialog[open]');

/** Alt+N 開啟記一筆。 */
function useQuickAddShortcut(quickAdd: () => void) {
  const { canWrite } = useActiveLedger();

  useEffect(() => {
    const handleKeyDown = (event: KeyboardEvent) => {
      const target = event.target as HTMLElement | null;
      if (
        !canWrite || event.defaultPrevented || event.repeat || event.isComposing
        || !event.altKey || event.ctrlKey || event.metaKey || event.shiftKey
        || (event.code !== 'KeyN' && event.key.toLowerCase() !== 'n')
        || target?.isContentEditable || target?.closest('input, textarea, select, [role="dialog"], dialog')
        || hasOpenDialog()
      ) return;
      event.preventDefault();
      quickAdd();
    };
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [canWrite, quickAdd]);
}

/** Ctrl+K／⌘K。在輸入框裡也能用，已經有對話框打開時不再疊一層。 */
function useSearchShortcut(open: boolean, onOpen: () => void) {
  useEffect(() => {
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.defaultPrevented || event.repeat || event.isComposing || event.altKey || event.shiftKey) return;
      if (!(event.ctrlKey || event.metaKey) || (event.code !== 'KeyK' && event.key.toLowerCase() !== 'k')) return;
      event.preventDefault(); // 面板已打開時也要擋，否則瀏覽器會跳到網址列
      if (!open && !hasOpenDialog()) onOpen();
    };
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [open, onOpen]);
}

/** 頂欄右側的工具，手機左邊多一個帳本切換。頁名、月份與按鈕由 PageHeader 疊在左邊。 */
export default function TopNav() {
  const { t } = useT();
  const { panel, setPanel, quickAdd } = useShell();
  const [hidden, setHidden] = useHideAmounts();
  const todo = useTodo(panel === 'todo');
  useQuickAddShortcut(quickAdd);
  useSearchShortcut(panel === 'search', () => setPanel('search'));

  const hideLabel = t('ui.shell.hideAmounts');
  const todoLabel = todo.total ? t('ui.shell.todo.count', { count: todo.total }) : t('ui.shell.todo.title');
  const searchLabel = t('ui.shell.search.placeholder');

  return (
    <header className="shell-bar">
      <div className="shell-bar-in">
        <div className="shell-who" data-quiet>
          <img src="/logo.svg" width="28" height="28" alt="" decoding="sync" />
          <LedgerSwitcher place="bar" />
        </div>
        <div className="shell-tools" data-quiet>
          <button type="button" className="shell-find" aria-label={searchLabel} aria-haspopup="dialog" aria-keyshortcuts="Control+K Meta+K" title={`${searchLabel}（Ctrl+K）`} data-focus-key="bar:search" onClick={() => setPanel('search')}>
            <Search size={20} strokeWidth={1.75} aria-hidden="true" /><span>{searchLabel}</span>
          </button>
          <button type="button" className="shell-icon" aria-label={hideLabel} aria-pressed={hidden} title={hideLabel} data-focus-key="bar:hide" onClick={() => setHidden(!hidden)}>
            {hidden ? <EyeOff size={20} strokeWidth={1.75} aria-hidden="true" /> : <Eye size={20} strokeWidth={1.75} aria-hidden="true" />}
          </button>
          <button type="button" className="shell-icon" aria-label={todoLabel} aria-haspopup="dialog" title={t('ui.shell.todo.title')} data-focus-key="bar:todo" onClick={() => setPanel('todo')}>
            <Bell size={20} strokeWidth={1.75} aria-hidden="true" />
            {todo.total > 0 && <span className="shell-count" aria-hidden="true">{todo.total > 99 ? '99+' : todo.total}</span>}
          </button>
          <button type="button" className="shell-add" aria-keyshortcuts="Alt+N" title={`${t('ui.shell.add')}（Alt+N）`} data-focus-key="bar:add" onClick={() => quickAdd()}>
            <Plus size={20} strokeWidth={2} aria-hidden="true" />{t('ui.shell.add')}
          </button>
        </div>
      </div>
      <TodoPanel open={panel === 'todo'} onClose={() => setPanel(null)} todo={todo} />
    </header>
  );
}
