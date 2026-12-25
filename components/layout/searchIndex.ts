import { MORE_PATH, SECTIONS } from './navigation';

/**
 * 搜尋面板的資料與比對，不含畫面。
 *
 * 一筆資料的 `label` 是譯文鍵，`words` 是別的說法：使用者會打「載具」而不是「發票」。
 * 新增頁面時，navigation.ts 加一列就會出現在這裡，只要補上同義詞。
 */
export type SearchKind = 'action' | 'page' | 'setting';

export type SearchEntry = {
  id: string;
  kind: SearchKind;
  /** 已翻譯的名稱。 */
  label: string;
  /** 在哪一區，例如「投資」，用來分辨同名的「交易」。 */
  hint?: string;
  path?: string;
  words?: string;
  admin?: boolean;
};

const WORDS: Record<string, string> = {
  '/dashboard': '首頁 儀表板 總覽 主頁 dashboard home',
  '/finance/transactions': '記帳 交易記錄 收支 支出 收入 轉帳 帳目 流水帳 明細 transactions',
  '/finance/calendar': '日曆 月曆 每日 行程 calendar',
  '/finance/invoices': '載具 電子發票 統一發票 發票存摺 財政部 手機條碼 收據 invoice',
  '/finance/reconciliation': '銀行對帳 對帳單 匯入帳單 核對 csv reconciliation',
  '/finance/accounts': '帳戶管理 銀行 現金 錢包 信用卡 卡費 繳卡費 還款 餘額 外幣 匯率 存款 account',
  '/stocks/portfolio': '持股 股票 庫存 市值 股價 現股 etf 投資組合 portfolio stock',
  '/stocks/transactions': '股票交易 買進 賣出 買賣 成交 下單',
  '/stocks/dividends': '股利 配息 除息 除權 配股 領息 dividend',
  '/stocks/realized': '損益 已實現 實現損益 賣出損益 獲利 賺賠',
  '/stocks/performance': '績效 報酬率 年化 績效分析 performance',
  '/stocks/settings': '定期定額 扣款 定時定額 自動買進',
  '/finance/budget': '預算 額度 上限 省錢 budget',
  '/finance/goals': '目標 儲蓄 存錢 存款目標 貸款 分期 房貸 車貸 還款計畫 goal loan',
  '/finance/recurring': '固定收支 訂閱 房租 月費 自動記帳 週期 薪水 recurring subscription',
  '/finance/reports': '報表 統計 圖表 趨勢 分析 分類統計 熱力圖 report',
  '/finance/info-board': '年度月表 資訊版 滿月資訊版 年度 月表 年報',
  '/settings': '設定 總覽 外觀 主題 深色 淺色 夜間 漲跌顏色 紅漲綠跌 偏好 settings theme',
  '/settings/account': '帳號 登入與安全 密碼 改密碼 通行金鑰 passkey 復原碼 裝置 登入紀錄 登出 時區 幣別 刪除帳號 個人資料 信箱 google account password',
  '/settings/notifications': '通知 提醒 推播 寄信 鈴鐺 notification',
  '/settings/ledgers': '帳本 共用帳本 共享 家庭 成員 邀請 權限 ledger',
  '/finance/categories': '分類 類別 種類 圖示 category',
  '/finance/tags': '標籤 標記 tag',
  '/settings/mcp': 'ai 工具 mcp 連線 claude chatgpt 助理',
  '/settings/mcp-connections': 'ai 已連接 授權 撤銷 mcp',
  '/settings/api-integration': 'api webhook token 金鑰 串接 自動化 捷徑',
  '/settings/export': '匯出 匯入 備份 還原 下載 excel csv restic export import backup',
  '/settings/admin': '管理員 後台 使用者 註冊 寄信 smtp 排程 稽核 admin',
};

/** 導覽結構裡的每一頁。沒有分頁的區就是那一頁本身。 */
export function pageEntries(t: (key: string) => string): SearchEntry[] {
  const entries = SECTIONS.flatMap(section => {
    const kind: SearchKind = section.id === 'settings' ? 'setting' : 'page';
    if (section.tabs.length === 0) return [{ id: section.path, path: section.path, kind, label: t(section.label), words: WORDS[section.path] }];
    return section.tabs.map(item => ({
      id: item.path, path: item.path, kind, label: t(item.label), hint: t(section.label), words: WORDS[item.path], admin: item.admin,
    }));
  });
  return [
    ...entries,
    { id: '/stocks/portfolio#stock-settings', path: '/stocks/portfolio#stock-settings', kind: 'setting', label: t('ui.invest.set.title'), hint: t('ui.shell.nav.invest'), words: '手續費 證交稅 費率 折讓 股票設定 交易設定 下市 漲跌顏色' },
    { id: '/settings/mcp-connections', path: '/settings/mcp-connections', kind: 'setting', label: t('nav.mcpConnections'), hint: t('ui.shell.nav.settings'), words: WORDS['/settings/mcp-connections'] },
    { id: MORE_PATH, path: MORE_PATH, kind: 'page', label: t('ui.shell.more.title'), words: '更多 全部 功能 版本 更新紀錄 底部導覽 more' },
    { id: '/api-credits', path: '/api-credits', kind: 'setting', label: t('ui.shell.more.credits'), words: 'api 授權 資料來源 開源 license' },
    { id: '/privacy', path: '/privacy', kind: 'setting', label: t('ui.shell.more.privacy'), words: '隱私權 個資 privacy' },
    { id: '/terms', path: '/terms', kind: 'setting', label: t('ui.shell.more.terms'), words: '條款 terms' },
  ];
}

/** 全形轉半形、去空白、小寫，「ＡＰＩ」和「api」才會是同一個字。 */
export const normalizeTerm = (value: string) => value.normalize('NFKC').toLocaleLowerCase().replace(/\s+/g, '');

/** 越小越前面，-1 是不符合。名稱比同義詞優先，開頭比中間優先。 */
function rank(entry: SearchEntry, term: string): number {
  const label = normalizeTerm(entry.label);
  if (label === term) return 0;
  if (label.startsWith(term)) return 1;
  const words = (entry.words ?? '').split(' ').map(normalizeTerm).filter(Boolean);
  if (words.includes(term)) return 2;
  if (label.includes(term)) return 3;
  if (words.some(word => word.startsWith(term))) return 4;
  if (normalizeTerm(`${entry.hint ?? ''}${entry.label}`).includes(term)) return 5;
  // 中文一個字太短，只比對開頭，否則「帳」會撈出一大半。
  if (term.length > 1 && words.some(word => word.includes(term))) return 6;
  // 打得比同義詞長：「發票載具」「信用卡帳單」。
  if (term.length > 2 && words.some(word => word.length > 1 && term.includes(word))) return 7;
  return -1;
}

export function searchEntries(entries: readonly SearchEntry[], query: string): SearchEntry[] {
  const term = normalizeTerm(query);
  if (!term) return [];
  return entries
    .map((entry, index) => ({ entry, index, score: rank(entry, term) }))
    .filter(item => item.score >= 0)
    .sort((a, b) => a.score - b.score || a.index - b.index)
    .map(item => item.entry);
}

const RECENT_KEY = 'assetpilot.search-recent';
const RECENT_LIMIT = 5;

/** 最近用過的項目，只存在這台裝置。存的是功能的代號，不含搜尋的字。 */
export function readRecent(): string[] {
  try {
    const value = JSON.parse(window.localStorage.getItem(RECENT_KEY) || '[]') as unknown;
    return Array.isArray(value) ? value.filter((id): id is string => typeof id === 'string').slice(0, RECENT_LIMIT) : [];
  } catch {
    return [];
  }
}

export function rememberRecent(id: string): void {
  try {
    window.localStorage.setItem(RECENT_KEY, JSON.stringify([id, ...readRecent().filter(item => item !== id)].slice(0, RECENT_LIMIT)));
  } catch {
    // 瀏覽器不給存時就沒有最近用過的清單。
  }
}
