import type { ComponentType, SVGProps } from 'react';
import {
  ArrowDownLeft,
  ArrowUpRight,
  Banknote,
  Bell,
  BookOpen,
  CalendarDays,
  ChartLine,
  ChartNoAxesCombined,
  ChartPie,
  CirclePlus,
  CircleSmall,
  ClipboardList,
  Coins,
  CreditCard,
  CupSoda,
  Download,
  Equal,
  Gamepad2,
  Gift,
  Grid2X2,
  HeartPulse,
  House,
  Landmark,
  ListChecks,
  Lock,
  Moon,
  PiggyBank,
  Repeat,
  Search,
  Settings2,
  ShieldCheck,
  ShoppingBag,
  Sun,
  Table2,
  Tag,
  Target,
  TrainFront,
  TrendingUp,
  Utensils,
  Wallet,
} from 'lucide-react';

export interface KawaiiIconProps extends SVGProps<SVGSVGElement> {
  size?: number;
  className?: string;
}

export interface KawaiiCategoryIconProps extends KawaiiIconProps {
  category?: string | null;
  type?: 'income' | 'expense' | 'transfer' | string;
}

export interface KawaiiEmptyStateProps extends KawaiiIconProps {
  variant?: 'cat' | 'bento' | 'pilot';
}

const STROKE_BASE = {
  strokeLinecap: 'round' as const,
  strokeLinejoin: 'round' as const,
};

// Kawaii pastel palette designed to harmonize on both Milk Washi (light) and Cozy Cocoa (dark)
const KAWAII_PINK = '#ff9ebb';
const KAWAII_PINK_SOFT = '#ffc2d4';
const KAWAII_MATCHA = '#7ed4a6';
const KAWAII_HONEY = '#ffd466';
const KAWAII_HONEY_SOFT = '#ffe8a3';
const KAWAII_SKY = '#9bd4ff';
const KAWAII_LAVENDER = '#c8b6ff';
const KAWAII_CREAM = '#fff8ef';
const KAWAII_COCOA = '#4a322c';

/**
 * 目標卡片與空白畫面的插圖人物。標誌是 public/logo.svg，兩者不同。
 * Cute Japanese Shiba-Neko Pilot Coin Mascot
 * Crisp 64x64 vector illustration with cream body, sakura blush, sky pilot goggles, and honey-gold wings.
 */
export function KawaiiPilotMascot({ size = 48, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 64 64"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      {/* Left & right golden pilot wings */}
      <path
        d="M14 33C7.5 31 5 26 7 22.5C9.5 24 12.5 25 15 26C10.5 27.5 9.5 29.5 14 33Z"
        fill={KAWAII_HONEY}
        stroke={KAWAII_COCOA}
        strokeWidth="2"
      />
      <path
        d="M50 33C56.5 31 59 26 57 22.5C54.5 24 51.5 25 49 26C53.5 27.5 54.5 29.5 50 33Z"
        fill={KAWAII_HONEY}
        stroke={KAWAII_COCOA}
        strokeWidth="2"
      />

      {/* Ears */}
      <path
        d="M16 25L13 11.5C12.7 10 14.3 9 15.6 9.8L25 16"
        fill={KAWAII_CREAM}
        stroke={KAWAII_COCOA}
        strokeWidth="2.2"
      />
      <path d="M16.8 21.5L15.2 13.5L21.5 17.5" fill={KAWAII_PINK_SOFT} />
      <path
        d="M48 25L51 11.5C51.3 10 49.7 9 48.4 9.8L39 16"
        fill={KAWAII_CREAM}
        stroke={KAWAII_COCOA}
        strokeWidth="2.2"
      />
      <path d="M47.2 21.5L48.8 13.5L42.5 17.5" fill={KAWAII_PINK_SOFT} />

      {/* Plump round Shiba-Neko head */}
      <ellipse
        cx="32"
        cy="34"
        rx="19"
        ry="17"
        fill={KAWAII_CREAM}
        stroke={KAWAII_COCOA}
        strokeWidth="2.2"
      />

      {/* Forehead pilot goggle strap */}
      <path
        d="M14.5 26.5C21 23 43 23 49.5 26.5"
        stroke="#8d6154"
        strokeWidth="3.2"
      />

      {/* Pilot goggles */}
      <circle cx="24" cy="24" r="5.5" fill={KAWAII_SKY} stroke={KAWAII_COCOA} strokeWidth="2" />
      <circle cx="40" cy="24" r="5.5" fill={KAWAII_SKY} stroke={KAWAII_COCOA} strokeWidth="2" />
      <path d="M29.5 24H34.5" stroke={KAWAII_COCOA} strokeWidth="2" />
      <path d="M22 22L24.2 20.5" stroke="#ffffff" strokeWidth="1.6" />
      <path d="M38 22L40.2 20.5" stroke="#ffffff" strokeWidth="1.6" />

      {/* Eyes */}
      <circle cx="23.5" cy="35" r="2.2" fill={KAWAII_COCOA} />
      <circle cx="40.5" cy="35" r="2.2" fill={KAWAII_COCOA} />
      <circle cx="22.8" cy="34.2" r="0.8" fill="#ffffff" />
      <circle cx="39.8" cy="34.2" r="0.8" fill="#ffffff" />

      {/* Rosy sakura blush cheeks */}
      <ellipse cx="19" cy="38.5" rx="3.2" ry="1.8" fill={KAWAII_PINK} fillOpacity="0.8" />
      <ellipse cx="45" cy="38.5" rx="3.2" ry="1.8" fill={KAWAII_PINK} fillOpacity="0.8" />

      {/* Cute :3 mouth & tiny nose */}
      <ellipse cx="32" cy="36.2" rx="1.5" ry="1" fill={KAWAII_COCOA} />
      <path
        d="M28.5 39C29.5 40.8 31.5 40.5 32 38.8C32.5 40.5 34.5 40.8 35.5 39"
        stroke={KAWAII_COCOA}
        strokeWidth="1.8"
      />

      {/* Honey-gold coin charm at chin */}
      <circle cx="32" cy="51.5" r="6" fill={KAWAII_HONEY} stroke={KAWAII_COCOA} strokeWidth="2" />
      <path d="M32 48.8V54.2M30 50.5L32 52.5L34 50.5" stroke={KAWAII_COCOA} strokeWidth="1.5" />

      {/* Twinkle sparkles */}
      <path d="M9 14L10 11.5L11 14L13.5 15L11 16L10 18.5L9 16L6.5 15Z" fill={KAWAII_HONEY} />
      <circle cx="55" cy="15" r="1.5" fill={KAWAII_PINK} />
    </svg>
  );
}

function outline(Icon: ComponentType<KawaiiIconProps>) {
  return function OutlineIcon({ size = 24, ...props }: KawaiiIconProps) {
    return <Icon {...props} size={size} strokeWidth={1.5} />;
  };
}

export const KawaiiCoinBadge = outline(Coins);
export const KawaiiHomeIcon = outline(House);
export const KawaiiWalletIcon = outline(Wallet);
export const KawaiiStockSproutIcon = outline(ChartNoAxesCombined);
export const KawaiiGridBentoIcon = outline(Grid2X2);
export const KawaiiPiggyBankIcon = outline(PiggyBank);
export const KawaiiBudgetJarIcon = outline(ClipboardList);
export const KawaiiTagRibbonIcon = outline(Tag);
export const KawaiiCalendarSakuraIcon = outline(CalendarDays);
export const KawaiiGoalStarIcon = outline(Target);
export const KawaiiRecurringLoopIcon = outline(Repeat);
export const KawaiiReportPieIcon = outline(ChartPie);
export const KawaiiReconcileStampIcon = outline(ListChecks);
export const KawaiiSettingsFlowerIcon = outline(Settings2);
export const KawaiiLedgerBookIcon = outline(BookOpen);
export const KawaiiBellIcon = outline(Bell);
export const KawaiiSparkleIcon = outline(CircleSmall);
export const KawaiiSunCloudIcon = outline(Sun);
export const KawaiiMoonCloudIcon = outline(Moon);
export const KawaiiPlusHeartIcon = outline(CirclePlus);
export const KawaiiIncomeLeafIcon = outline(ArrowDownLeft);
export const KawaiiExpenseBerryIcon = outline(ArrowUpRight);
export const KawaiiNetCrownIcon = outline(Equal);
export const KawaiiFoodOnigiriIcon = outline(Utensils);
export const KawaiiDrinkBobaIcon = outline(CupSoda);
export const KawaiiTransportTrainIcon = outline(TrainFront);
export const KawaiiShoppingBagIcon = outline(ShoppingBag);
export const KawaiiHousingHouseIcon = outline(House);
export const KawaiiHealthHeartIcon = outline(HeartPulse);
export const KawaiiEntertainmentGameIcon = outline(Gamepad2);
export const KawaiiSalaryEnvelopeIcon = outline(Banknote);
export const KawaiiInvestmentChartIcon = outline(ChartLine);
export const KawaiiGiftBoxIcon = outline(Gift);
export const KawaiiBankBuildingIcon = outline(Landmark);
export const KawaiiCreditCardIcon = outline(CreditCard);
export const KawaiiCashBillIcon = outline(Banknote);
export const KawaiiLockHeartIcon = outline(Lock);
export const KawaiiShieldCheckIcon = outline(ShieldCheck);
export const KawaiiExportTrayIcon = outline(Download);
export const KawaiiSearchGlassIcon = outline(Search);
export const KawaiiInfoBoardIcon = outline(Table2);
export const KawaiiTrendUpIcon = outline(TrendingUp);
export const KawaiiDividendCoinIcon = outline(Coins);

export function KawaiiCategoryIcon({ category, type, size = 20, className, ...props }: KawaiiCategoryIconProps) {
  const key = (category ?? '').trim().toLowerCase();

  if (key) {
    if (/(drink|coffee|cafe|tea|boba|milk|bar|飲料|飲品|咖啡|茶|手搖|酒|ドリンク)/.test(key)) {
      return <KawaiiDrinkBobaIcon size={size} className={className} {...props} />;
    }
    if (/(food|meal|eat|lunch|dinner|breakfast|snack|restaurant|grocery|groceries|餐飲|飲食|食|吃|外食|早餐|午餐|晚餐|零食|超市|買菜|食費)/.test(key)) {
      return <KawaiiFoodOnigiriIcon size={size} className={className} {...props} />;
    }
    if (/(transport|transit|bus|train|mrt|subway|taxi|uber|car|gas|fuel|parking|flight|travel|交通|捷運|公車|火車|高鐵|計程車|加油|停車|機票|旅遊|交通費)/.test(key)) {
      return <KawaiiTransportTrainIcon size={size} className={className} {...props} />;
    }
    if (/(shop|shopping|cloth|fashion|clothes|amazon|mall|daily|store|購物|網購|服飾|衣服|日用品|百貨|買い物)/.test(key)) {
      return <KawaiiShoppingBagIcon size={size} className={className} {...props} />;
    }
    if (/(house|housing|rent|mortgage|home|utility|utilities|water|electric|internet|phone|居住|房租|房貸|水電|瓦斯|網路|電信|住居)/.test(key)) {
      return <KawaiiHousingHouseIcon size={size} className={className} {...props} />;
    }
    if (/(health|medical|doctor|clinic|hospital|pharmacy|fitness|gym|beauty|醫療|健康|看病|藥局|運動|健身|美容|医療)/.test(key)) {
      return <KawaiiHealthHeartIcon size={size} className={className} {...props} />;
    }
    if (/(entertain|game|movie|music|stream|fun|hobby|book|study|edu|娛樂|遊戲|電影|音樂|訂閱|書籍|學習|教育|趣味)/.test(key)) {
      return <KawaiiEntertainmentGameIcon size={size} className={className} {...props} />;
    }
    if (/(salary|wage|payroll|bonus|income|freelance|paycheck|薪水|薪資|工資|獎金|兼職|給料)/.test(key)) {
      return <KawaiiSalaryEnvelopeIcon size={size} className={className} {...props} />;
    }
    if (/(invest|stock|dividend|etf|fund|crypto|interest|投資|股票|股息|配息|基金|利息|投資)/.test(key)) {
      return <KawaiiInvestmentChartIcon size={size} className={className} {...props} />;
    }
    if (/(gift|present|red.?envelope|donation|charity|禮物|紅包|禮金|捐款|送禮|プレゼント)/.test(key)) {
      return <KawaiiGiftBoxIcon size={size} className={className} {...props} />;
    }
    if (/(transfer|repay|credit|card|轉帳|還款|信用卡|卡費)/.test(key)) {
      return <KawaiiRecurringLoopIcon size={size} className={className} {...props} />;
    }
  }

  if (type === 'income') {
    return <KawaiiIncomeLeafIcon size={size} className={className} {...props} />;
  }
  if (type === 'expense') {
    return <KawaiiExpenseBerryIcon size={size} className={className} {...props} />;
  }
  if (type === 'transfer') {
    return <KawaiiRecurringLoopIcon size={size} className={className} {...props} />;
  }

  return <KawaiiTagRibbonIcon size={size} className={className} {...props} />;
}

/**
 * Empty State Illustration: Sleeping calico/shiba-neko curled on a warm honey coin cushion
 */
export function KawaiiSleepingCatCoin({ size = 112, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 120 120"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      {/* Soft pastel halo */}
      <circle cx="60" cy="64" r="44" fill={KAWAII_PINK_SOFT} fillOpacity="0.28" />

      {/* Warm honey coin cushion */}
      <ellipse cx="60" cy="86" rx="40" ry="13" fill={KAWAII_HONEY} stroke={KAWAII_COCOA} strokeWidth="2.5" />
      <ellipse cx="60" cy="84" rx="32" ry="8" fill={KAWAII_HONEY_SOFT} fillOpacity="0.7" />

      {/* Sleeping curled cat body */}
      <ellipse cx="62" cy="70" rx="26" ry="17" fill={KAWAII_CREAM} stroke={KAWAII_COCOA} strokeWidth="2.5" />

      {/* Curled tail */}
      <path
        d="M84 74C92 74 96 68 92 63C88.5 59 83 62 84 66"
        fill={KAWAII_CREAM}
        stroke={KAWAII_COCOA}
        strokeWidth="2.5"
      />

      {/* Cat head & ears */}
      <path d="M36 59L34 45L45 52" fill={KAWAII_CREAM} stroke={KAWAII_COCOA} strokeWidth="2.5" />
      <path d="M37 56L36 48L43 52.5" fill={KAWAII_PINK_SOFT} />
      <path d="M55 52L63 44L64 58" fill={KAWAII_CREAM} stroke={KAWAII_COCOA} strokeWidth="2.5" />
      <path d="M56.5 52.5L61.5 47.5L62 55" fill={KAWAII_PINK_SOFT} />
      <ellipse cx="50" cy="65" rx="16" ry="14" fill={KAWAII_CREAM} stroke={KAWAII_COCOA} strokeWidth="2.5" />

      {/* Peaceful sleeping eyes & blush */}
      <path d="M40 65.5C41.5 67 44 67 45.5 65.5" stroke={KAWAII_COCOA} strokeWidth="2" />
      <path d="M53.5 65.5C55 67 57.5 67 59 65.5" stroke={KAWAII_COCOA} strokeWidth="2" />
      <ellipse cx="40" cy="69.5" rx="3" ry="1.8" fill={KAWAII_PINK} fillOpacity="0.8" />
      <ellipse cx="59" cy="69.5" rx="3" ry="1.8" fill={KAWAII_PINK} fillOpacity="0.8" />
      <path d="M48 68.5C48.8 69.8 50.5 69.8 51.2 68.5" stroke={KAWAII_COCOA} strokeWidth="1.8" />

      {/* Floating Zzz & sparkles */}
      <path d="M71 39H77L71 45H77" stroke={KAWAII_PINK} strokeWidth="2.2" />
      <path d="M81 30H85.5L81 34.5H85.5" stroke={KAWAII_LAVENDER} strokeWidth="2" />
      <path d="M27 37L28.5 33.5L30 37L33.5 38.5L30 40L28.5 43.5L27 40L23.5 38.5Z" fill={KAWAII_HONEY} />
      <circle cx="91" cy="46" r="2.5" fill={KAWAII_MATCHA} />
    </svg>
  );
}

/**
 * Empty State Illustration: Cute open Japanese bento box with smiling onigiri
 */
export function KawaiiEmptyBento({ size = 112, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 120 120"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <circle cx="60" cy="60" r="44" fill={KAWAII_HONEY_SOFT} fillOpacity="0.32" />

      {/* Bento outer tray */}
      <rect x="20" y="38" width="80" height="54" rx="14" fill={KAWAII_PINK_SOFT} stroke={KAWAII_COCOA} strokeWidth="2.5" />
      <rect x="26" y="44" width="68" height="42" rx="10" fill={KAWAII_CREAM} stroke={KAWAII_COCOA} strokeWidth="2" />

      {/* Divider */}
      <path d="M62 44V86" stroke={KAWAII_COCOA} strokeWidth="2" strokeDasharray="4 4" />

      {/* Smiling Onigiri in left compartment */}
      <path
        d="M44 52C39 52 31 64 31 71C31 75.5 34.5 78 39 78H49C53.5 78 57 75.5 57 71C57 64 49 52 44 52Z"
        fill="#ffffff"
        stroke={KAWAII_COCOA}
        strokeWidth="2.2"
      />
      <rect x="38.5" y="70" width="11" height="8" rx="1.5" fill={KAWAII_COCOA} />
      <circle cx="40.5" cy="63" r="1.4" fill={KAWAII_COCOA} />
      <circle cx="47.5" cy="63" r="1.4" fill={KAWAII_COCOA} />
      <ellipse cx="38" cy="66" rx="2.2" ry="1.3" fill={KAWAII_PINK} />
      <ellipse cx="50" cy="66" rx="2.2" ry="1.3" fill={KAWAII_PINK} />

      {/* Right compartment dotted placeholder & tiny cherry */}
      <circle cx="78" cy="65" r="11" stroke={KAWAII_PINK} strokeWidth="2" strokeDasharray="4 3" />
      <circle cx="78" cy="66" r="4" fill={KAWAII_MATCHA} fillOpacity="0.65" stroke={KAWAII_COCOA} strokeWidth="1.6" />

      {/* Sparkles */}
      <path d="M88 26L89.5 22.5L91 26L94.5 27.5L91 29L89.5 32.5L88 29L84.5 27.5Z" fill={KAWAII_HONEY} />
      <circle cx="28" cy="29" r="2.5" fill={KAWAII_PINK} />
    </svg>
  );
}

/**
 * Unified Empty State Illustration wrapper (supports variant: 'cat' | 'bento' | 'pilot')
 */
export function KawaiiEmptyState({ variant = 'cat', size = 112, className, ...props }: KawaiiEmptyStateProps) {
  if (variant === 'bento') {
    return <KawaiiEmptyBento size={size} className={className} {...props} />;
  }
  if (variant === 'pilot') {
    return <KawaiiPilotMascot size={size} className={className} {...props} />;
  }
  return <KawaiiSleepingCatCoin size={size} className={className} {...props} />;
}
