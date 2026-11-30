import type { SVGProps } from 'react';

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
const KAWAII_INK = 'currentColor';
const KAWAII_PINK = '#ff9ebb';
const KAWAII_PINK_SOFT = '#ffc2d4';
const KAWAII_MATCHA = '#7ed4a6';
const KAWAII_HONEY = '#ffd466';
const KAWAII_HONEY_SOFT = '#ffe8a3';
const KAWAII_SKY = '#9bd4ff';
const KAWAII_LAVENDER = '#c8b6ff';
const KAWAII_BERRY = '#ff85a1';
const KAWAII_CREAM = '#fff8ef';
const KAWAII_COCOA = '#4a322c';

/**
 * Brand Mascot: Cute Japanese Shiba-Neko Pilot Coin Mascot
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

/**
 * Brand Coin Badge: Shiny winged honey-gold kawaii coin
 */
export function KawaiiCoinBadge({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <path
        d="M4.5 12.5C2.5 11.5 2 9.2 3.2 8C4.4 8.8 5.5 9.4 6.5 9.8"
        fill={KAWAII_HONEY_SOFT}
        stroke={KAWAII_INK}
        strokeWidth="1.6"
      />
      <path
        d="M19.5 12.5C21.5 11.5 22 9.2 20.8 8C19.6 8.8 18.5 9.4 17.5 9.8"
        fill={KAWAII_HONEY_SOFT}
        stroke={KAWAII_INK}
        strokeWidth="1.6"
      />
      <circle
        cx="12"
        cy="12.5"
        r="7.2"
        fill={KAWAII_HONEY}
        fillOpacity="0.65"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <circle cx="12" cy="12.5" r="4.8" stroke={KAWAII_INK} strokeWidth="1.2" strokeOpacity="0.45" />
      <path d="M12 9.5V15.5M10.2 10.8L12 12.8L13.8 10.8M10.2 13.5H13.8" stroke={KAWAII_INK} strokeWidth="1.5" />
      <circle cx="18.5" cy="5" r="1.1" fill={KAWAII_PINK} />
    </svg>
  );
}

/**
 * Main Nav: Cozy Japanese cottage home with heart window
 */
export function KawaiiHomeIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <path
        d="M5 10.5V18.5C5 19.6 5.9 20.5 7 20.5H17C18.1 20.5 19 19.6 19 18.5V10.5"
        fill={KAWAII_INK}
        fillOpacity="0.08"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path
        d="M3 11.2L10.7 4.6C11.45 3.95 12.55 3.95 13.3 4.6L21 11.2"
        fill={KAWAII_PINK}
        fillOpacity="0.35"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path
        d="M12 16.5C12 16.5 9.5 14.9 9.5 13.2C9.5 12.2 10.3 11.5 11.2 11.5C11.7 11.5 12 11.8 12 12.1C12 11.8 12.3 11.5 12.8 11.5C13.7 11.5 14.5 12.2 14.5 13.2C14.5 14.9 12 16.5 12 16.5Z"
        fill={KAWAII_PINK}
        stroke={KAWAII_INK}
        strokeWidth="1.5"
      />
      <circle cx="17.5" cy="5.5" r="1" fill={KAWAII_HONEY} />
    </svg>
  );
}

/**
 * Main Nav: Plump kawaii pastel wallet with clasp & peeking coin
 */
export function KawaiiWalletIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <circle cx="15.5" cy="6.2" r="2.7" fill={KAWAII_HONEY} stroke={KAWAII_INK} strokeWidth="1.6" />
      <rect
        x="3.5"
        y="7.5"
        width="17"
        height="12.5"
        rx="3.5"
        fill={KAWAII_PINK_SOFT}
        fillOpacity="0.4"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path
        d="M14.5 12H20.5V15.5H14.5C13.5 15.5 12.8 14.7 12.8 13.75C12.8 12.8 13.5 12 14.5 12Z"
        fill={KAWAII_HONEY_SOFT}
        stroke={KAWAII_INK}
        strokeWidth="1.7"
      />
      <circle cx="15.2" cy="13.75" r="0.9" fill={KAWAII_INK} />
      <circle cx="7.8" cy="15.2" r="1" fill={KAWAII_PINK} fillOpacity="0.85" />
    </svg>
  );
}

/**
 * Main Nav / Stocks: Cute matcha sprout growing from a happy coin pot
 */
export function KawaiiStockSproutIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      {/* Matcha leaves */}
      <path
        d="M12 13C12 9 8.5 6.5 5 7C5 10.5 8 13 12 13Z"
        fill={KAWAII_MATCHA}
        fillOpacity="0.7"
        stroke={KAWAII_INK}
        strokeWidth="1.7"
      />
      <path
        d="M12 12C12 7.5 15.8 5 19.5 5.5C19.5 9.5 16 12 12 12Z"
        fill={KAWAII_MATCHA}
        fillOpacity="0.85"
        stroke={KAWAII_INK}
        strokeWidth="1.7"
      />
      <path d="M12 15.5V11.5" stroke={KAWAII_INK} strokeWidth="1.8" />
      {/* Coin pot */}
      <path
        d="M7 15.5H17L15.8 20C15.6 20.6 15 21 14.3 21H9.7C9 21 8.4 20.6 8.2 20L7 15.5Z"
        fill={KAWAII_HONEY}
        fillOpacity="0.65"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path d="M18.5 3.5L19 2.2L19.5 3.5L20.8 4L19.5 4.5L19 5.8L18.5 4.5L17.2 4Z" fill={KAWAII_HONEY} />
    </svg>
  );
}

/**
 * Main Nav: Cozy 4-compartment Japanese bento grid
 */
export function KawaiiGridBentoIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <rect x="3.5" y="3.5" width="7.2" height="7.2" rx="2.2" fill={KAWAII_PINK_SOFT} fillOpacity="0.6" stroke={KAWAII_INK} strokeWidth="1.8" />
      <rect x="13.3" y="3.5" width="7.2" height="7.2" rx="2.2" fill={KAWAII_HONEY_SOFT} fillOpacity="0.7" stroke={KAWAII_INK} strokeWidth="1.8" />
      <rect x="3.5" y="13.3" width="7.2" height="7.2" rx="2.2" fill={KAWAII_MATCHA} fillOpacity="0.55" stroke={KAWAII_INK} strokeWidth="1.8" />
      <rect x="13.3" y="13.3" width="7.2" height="7.2" rx="2.2" fill={KAWAII_SKY} fillOpacity="0.55" stroke={KAWAII_INK} strokeWidth="1.8" />
      <circle cx="16.9" cy="7.1" r="1" fill={KAWAII_INK} fillOpacity="0.75" />
    </svg>
  );
}

/**
 * Feature: Chubby kawaii piggy bank with sakura cheek & coin slot
 */
export function KawaiiPiggyBankIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <circle cx="11.5" cy="4.8" r="2" fill={KAWAII_HONEY} stroke={KAWAII_INK} strokeWidth="1.5" />
      <path
        d="M5.5 13C5.5 9.5 8.3 7.5 12 7.5C13.6 7.5 15 7.9 16 8.6L17.5 6.8L18.2 9.5C19 10.3 19.6 11.4 19.8 12.6H21V15.4H19.6C19.2 17 18.2 18.1 17 18.8V20.5H14.5V19.4H10V20.5H7.5V18.3C6.2 17.2 5.5 15.3 5.5 13Z"
        fill={KAWAII_PINK_SOFT}
        fillOpacity="0.65"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path d="M5.5 12.5C4 12.2 3.2 11 4 10.2C4.6 9.6 5.4 10.2 5 11" stroke={KAWAII_INK} strokeWidth="1.6" />
      <circle cx="15.8" cy="12" r="0.9" fill={KAWAII_INK} />
      <circle cx="14.2" cy="14.5" r="1.2" fill={KAWAII_PINK} fillOpacity="0.85" />
      <path d="M10.2 9.8H13.2" stroke={KAWAII_INK} strokeWidth="1.5" />
    </svg>
  );
}

/**
 * Feature: Cozy honey/budget mason jar with ribbon & coin
 */
export function KawaiiBudgetJarIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <rect x="7.5" y="3.5" width="9" height="3" rx="1.2" fill={KAWAII_PINK_SOFT} fillOpacity="0.7" stroke={KAWAII_INK} strokeWidth="1.7" />
      <path
        d="M6.5 8.5C6.5 7.4 7.4 6.5 8.5 6.5H15.5C16.6 6.5 17.5 7.4 17.5 8.5V18C17.5 19.65 16.15 21 14.5 21H9.5C7.85 21 6.5 19.65 6.5 18V8.5Z"
        fill={KAWAII_INK}
        fillOpacity="0.06"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path
        d="M6.8 14H17.2V18C17.2 19.5 16 20.7 14.5 20.7H9.5C8 20.7 6.8 19.5 6.8 18V14Z"
        fill={KAWAII_HONEY}
        fillOpacity="0.65"
      />
      <circle cx="12" cy="14" r="2.6" fill={KAWAII_HONEY_SOFT} stroke={KAWAII_INK} strokeWidth="1.5" />
      <path d="M12 12.8V15.2" stroke={KAWAII_INK} strokeWidth="1.3" />
    </svg>
  );
}

/**
 * Feature: Cute kawaii gift tag with ribbon bow
 */
export function KawaiiTagRibbonIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <path
        d="M11.5 4.2L19.2 11.9C20 12.7 20 14 19.2 14.8L14.3 19.7C13.5 20.5 12.2 20.5 11.4 19.7L3.7 12V5.8C3.7 4.9 4.4 4.2 5.3 4.2H11.5Z"
        fill={KAWAII_LAVENDER}
        fillOpacity="0.45"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <circle cx="8" cy="8.5" r="1.4" fill={KAWAII_HONEY} stroke={KAWAII_INK} strokeWidth="1.4" />
      <path
        d="M13 13.8C13 13.8 11.8 12.8 12.4 12C13 11.2 14.2 12.4 14.2 12.4C14.2 12.4 15.4 11.2 16 12C16.6 12.8 15.4 13.8 15.4 13.8"
        fill={KAWAII_PINK}
        stroke={KAWAII_INK}
        strokeWidth="1.4"
      />
    </svg>
  );
}

/**
 * Feature: Planner calendar with a cute sakura flower accent
 */
export function KawaiiCalendarSakuraIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <rect
        x="3.5"
        y="5"
        width="17"
        height="15.5"
        rx="3"
        fill={KAWAII_INK}
        fillOpacity="0.06"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path d="M3.5 9.5H20.5" stroke={KAWAII_INK} strokeWidth="1.7" />
      <path d="M8 3.2V6.4M16 3.2V6.4" stroke={KAWAII_INK} strokeWidth="1.8" />
      {/* Sakura flower */}
      <circle cx="12" cy="14" r="1.4" fill={KAWAII_PINK} />
      <circle cx="10.2" cy="15.3" r="1.4" fill={KAWAII_PINK_SOFT} />
      <circle cx="13.8" cy="15.3" r="1.4" fill={KAWAII_PINK_SOFT} />
      <circle cx="10.8" cy="17.2" r="1.4" fill={KAWAII_PINK_SOFT} />
      <circle cx="13.2" cy="17.2" r="1.4" fill={KAWAII_PINK_SOFT} />
      <circle cx="12" cy="15.6" r="1" fill={KAWAII_HONEY} />
    </svg>
  );
}

/**
 * Feature: Plump kawaii goal star with rosy cheeks
 */
export function KawaiiGoalStarIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <path
        d="M12 3.2L14.6 8.4L20.3 9.2L16.1 13.2L17.1 18.9L12 16.2L6.9 18.9L7.9 13.2L3.7 9.2L9.4 8.4L12 3.2Z"
        fill={KAWAII_HONEY}
        fillOpacity="0.65"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <circle cx="10" cy="11.8" r="0.8" fill={KAWAII_INK} />
      <circle cx="14" cy="11.8" r="0.8" fill={KAWAII_INK} />
      <circle cx="12" cy="13.3" r="0.9" fill={KAWAII_PINK} />
    </svg>
  );
}

/**
 * Feature: Soft recurring arrows loop with tiny heart core
 */
export function KawaiiRecurringLoopIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <path d="M17.5 6.8C16 5.2 13.9 4.5 11.7 4.6C7.8 4.8 4.6 8 4.5 12" stroke={KAWAII_INK} strokeWidth="1.8" />
      <path d="M15.2 7.2H18V4.4" stroke={KAWAII_INK} strokeWidth="1.8" />
      <path d="M6.5 17.2C8 18.8 10.1 19.5 12.3 19.4C16.2 19.2 19.4 16 19.5 12" stroke={KAWAII_INK} strokeWidth="1.8" />
      <path d="M8.8 16.8H6V19.6" stroke={KAWAII_INK} strokeWidth="1.8" />
      <path
        d="M12 14.8C12 14.8 9.6 13.2 9.6 11.6C9.6 10.7 10.3 10 11.1 10C11.6 10 11.9 10.3 12 10.6C12.1 10.3 12.4 10 12.9 10C13.7 10 14.4 10.7 14.4 11.6C14.4 13.2 12 14.8 12 14.8Z"
        fill={KAWAII_PINK}
        stroke={KAWAII_INK}
        strokeWidth="1.4"
      />
    </svg>
  );
}

/**
 * Feature: Pastel tart / pie report chart with popped slice
 */
export function KawaiiReportPieIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <path
        d="M11 4.8C6.9 5.2 3.8 8.6 3.8 12.8C3.8 17.2 7.4 20.8 11.8 20.8C16 20.8 19.4 17.7 19.8 13.6H11V4.8Z"
        fill={KAWAII_SKY}
        fillOpacity="0.45"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path
        d="M13.5 3.6V11.2H21C20.7 7.1 17.5 3.9 13.5 3.6Z"
        fill={KAWAII_PINK}
        fillOpacity="0.65"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <circle cx="8.2" cy="15.5" r="1.1" fill={KAWAII_HONEY} />
    </svg>
  );
}

/**
 * Feature: Cozy Japanese hanko stamp with check seal
 */
export function KawaiiReconcileStampIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <path
        d="M9.5 6C9.5 4.3 10.6 3.2 12 3.2C13.4 3.2 14.5 4.3 14.5 6C14.5 7.4 13.6 8.3 13.6 9.8V12.5H10.4V9.8C10.4 8.3 9.5 7.4 9.5 6Z"
        fill={KAWAII_HONEY_SOFT}
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <rect
        x="4.5"
        y="12.5"
        width="15"
        height="4.5"
        rx="1.8"
        fill={KAWAII_PINK_SOFT}
        fillOpacity="0.65"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path d="M5.5 20H18.5" stroke={KAWAII_BERRY} strokeWidth="2.2" />
      <path d="M16.8 6.8L18 8L20.5 5.2" stroke={KAWAII_MATCHA} strokeWidth="2" />
    </svg>
  );
}

/**
 * Feature: Puffy kawaii 6-petal flower gear for Settings
 */
export function KawaiiSettingsFlowerIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <path
        d="M12 3.2C13.4 3.2 14.5 4.1 14.8 5.4C16 4.9 17.5 5.3 18.2 6.4C19 7.6 18.7 9.1 17.7 9.9C18.9 10.5 19.6 11.8 19.3 13.2C19 14.5 17.8 15.4 16.5 15.4C16.9 16.7 16.3 18.1 15.1 18.8C13.9 19.4 12.4 19 11.7 17.9C11 19 9.5 19.4 8.3 18.8C7.1 18.1 6.5 16.7 6.9 15.4C5.6 15.4 4.4 14.5 4.1 13.2C3.8 11.8 4.5 10.5 5.7 9.9C4.7 9.1 4.4 7.6 5.2 6.4C5.9 5.3 7.4 4.9 8.6 5.4C8.9 4.1 10.6 3.2 12 3.2Z"
        fill={KAWAII_LAVENDER}
        fillOpacity="0.45"
        stroke={KAWAII_INK}
        strokeWidth="1.7"
      />
      <circle cx="11.7" cy="11.5" r="3" fill={KAWAII_HONEY} stroke={KAWAII_INK} strokeWidth="1.7" />
    </svg>
  );
}

/**
 * Feature: Stitched Japanese kakeibo ledger notebook with ribbon bookmark
 */
export function KawaiiLedgerBookIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <rect
        x="5"
        y="3.5"
        width="14.5"
        height="17"
        rx="2.8"
        fill={KAWAII_HONEY_SOFT}
        fillOpacity="0.5"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path d="M8.5 3.5V20.5" stroke={KAWAII_INK} strokeWidth="1.6" />
      <path d="M13 3.5V9L14.5 7.7L16 9V3.5" fill={KAWAII_PINK} stroke={KAWAII_INK} strokeWidth="1.4" />
      <circle cx="14" cy="14" r="2.2" fill={KAWAII_HONEY} stroke={KAWAII_INK} strokeWidth="1.4" />
    </svg>
  );
}

/**
 * Control: Plump kawaii notification bell with little ribbon
 */
export function KawaiiBellIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <path
        d="M18 14.8V10.5C18 7.2 15.3 4.5 12 4.5C8.7 4.5 6 7.2 6 10.5V14.8L4.3 17H19.7L18 14.8Z"
        fill={KAWAII_HONEY}
        fillOpacity="0.55"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path d="M10 17.5C10.3 18.8 11.1 19.6 12 19.6C12.9 19.6 13.7 18.8 14 17.5" stroke={KAWAII_INK} strokeWidth="1.8" />
      <circle cx="12" cy="3.5" r="1" fill={KAWAII_PINK} stroke={KAWAII_INK} strokeWidth="1.3" />
    </svg>
  );
}

/**
 * Accent: Kirakira 4-point kawaii sparkles
 */
export function KawaiiSparkleIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <path
        d="M11.5 3.5L13.5 9L19 11L13.5 13L11.5 18.5L9.5 13L4 11L9.5 9L11.5 3.5Z"
        fill={KAWAII_HONEY}
        fillOpacity="0.7"
        stroke={KAWAII_INK}
        strokeWidth="1.7"
      />
      <path d="M18.5 15.5L19.2 17.2L21 18L19.2 18.8L18.5 20.5L17.8 18.8L16 18L17.8 17.2Z" fill={KAWAII_PINK} />
      <circle cx="5.5" cy="5.5" r="1.1" fill={KAWAII_MATCHA} />
    </svg>
  );
}

/**
 * Theme Toggle (Light): Warm sunshine peeking behind a fluffy cloud
 */
export function KawaiiSunCloudIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <circle cx="15" cy="9" r="4" fill={KAWAII_HONEY} stroke={KAWAII_INK} strokeWidth="1.6" />
      <path d="M15 3V4M20.2 6L19.3 6.6M21 10.5H20" stroke={KAWAII_INK} strokeWidth="1.5" />
      <path
        d="M7 18.5H16.5C18.4 18.5 19.8 17.1 19.8 15.3C19.8 13.7 18.6 12.4 17 12.2C16.3 10.1 14.4 8.7 12.1 8.7C9.4 8.7 7.2 10.8 7 13.4C5.3 13.7 4 15.1 4 16.8C4 17.8 5.2 18.5 7 18.5Z"
        fill={KAWAII_CREAM}
        fillOpacity="0.85"
        stroke={KAWAII_INK}
        strokeWidth="1.7"
      />
      <circle cx="10" cy="15" r="0.8" fill={KAWAII_PINK} />
      <circle cx="13.8" cy="15" r="0.8" fill={KAWAII_PINK} />
    </svg>
  );
}

/**
 * Theme Toggle (Dark): Cozy crescent moon & star on a cloud
 */
export function KawaiiMoonCloudIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <path
        d="M15.8 4.2C13.1 4.5 11.2 6.8 11.5 9.6C11.8 12.3 14.1 14.2 16.9 13.9C17.9 13.8 18.8 13.4 19.5 12.7C18.3 12.9 17.1 12.5 16.3 11.6C15.1 10.3 15.2 8.2 16.5 7C17 6.5 17.6 6.2 18.3 6.1C17.6 4.9 16.8 4.1 15.8 4.2Z"
        fill={KAWAII_HONEY}
        stroke={KAWAII_INK}
        strokeWidth="1.6"
      />
      <path
        d="M6.5 19H15.5C17.2 19 18.5 17.8 18.5 16.2C18.5 14.8 17.4 13.6 16 13.4C15.4 11.7 13.8 10.5 11.9 10.5C9.6 10.5 7.7 12.3 7.5 14.5C5.9 14.7 4.7 16 4.7 17.5C4.7 18.4 5.5 19 6.5 19Z"
        fill={KAWAII_LAVENDER}
        fillOpacity="0.5"
        stroke={KAWAII_INK}
        strokeWidth="1.7"
      />
      <circle cx="8" cy="6.5" r="1" fill={KAWAII_HONEY} />
    </svg>
  );
}

/**
 * Quick Action: Cute rounded plus with a floating kawaii heart
 */
export function KawaiiPlusHeartIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <circle
        cx="11.5"
        cy="12.5"
        r="8"
        fill={KAWAII_PINK_SOFT}
        fillOpacity="0.45"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path d="M11.5 9V16M8 12.5H15" stroke={KAWAII_INK} strokeWidth="2" />
      <path
        d="M18.5 7.5C18.5 7.5 16.5 6.1 16.5 4.8C16.5 4 17.1 3.4 17.8 3.4C18.2 3.4 18.4 3.6 18.5 3.9C18.6 3.6 18.8 3.4 19.2 3.4C19.9 3.4 20.5 4 20.5 4.8C20.5 6.1 18.5 7.5 18.5 7.5Z"
        fill={KAWAII_BERRY}
        stroke={KAWAII_INK}
        strokeWidth="1.3"
      />
    </svg>
  );
}

/**
 * KPI Income: Fresh matcha green twin-leaf sprout with upward sparkle
 */
export function KawaiiIncomeLeafIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <path
        d="M12 14C12 9 7.8 5.5 3.8 6.2C3.8 10.5 7.2 14 12 14Z"
        fill={KAWAII_MATCHA}
        fillOpacity="0.7"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path
        d="M12 13C12 7.5 16.2 4.5 20.2 5C20.2 9.5 16.8 13 12 13Z"
        fill={KAWAII_MATCHA}
        fillOpacity="0.9"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path d="M12 12V20.5" stroke={KAWAII_INK} strokeWidth="1.8" />
      <path d="M7.5 20.5H16.5" stroke={KAWAII_INK} strokeWidth="1.8" />
      <circle cx="6" cy="17.5" r="1" fill={KAWAII_HONEY} />
    </svg>
  );
}

/**
 * KPI Expense: Cute plump strawberry / sakura berry
 */
export function KawaiiExpenseBerryIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <path
        d="M12 7.2C8 7.2 5.2 9.8 5.8 13.6C6.4 17.5 9.5 20.5 12 20.5C14.5 20.5 17.6 17.5 18.2 13.6C18.8 9.8 16 7.2 12 7.2Z"
        fill={KAWAII_BERRY}
        fillOpacity="0.58"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path
        d="M8.5 7.5C9.5 5.6 11 4.5 12 4.5C13 4.5 14.5 5.6 15.5 7.5L13.5 8.2L12 6.8L10.5 8.2L8.5 7.5Z"
        fill={KAWAII_MATCHA}
        stroke={KAWAII_INK}
        strokeWidth="1.5"
      />
      <path d="M12 4.5V3" stroke={KAWAII_INK} strokeWidth="1.7" />
      <circle cx="9.8" cy="12" r="0.8" fill={KAWAII_HONEY_SOFT} />
      <circle cx="14.2" cy="12" r="0.8" fill={KAWAII_HONEY_SOFT} />
      <circle cx="12" cy="15.2" r="0.8" fill={KAWAII_HONEY_SOFT} />
    </svg>
  );
}

/**
 * KPI Net Worth: Adorable honey-gold crown with pastel gems
 */
export function KawaiiNetCrownIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      {...STROKE_BASE}
      {...props}
    >
      <path
        d="M4.2 16.8L3.5 8.5L8.2 12L12 6.5L15.8 12L20.5 8.5L19.8 16.8C19.7 17.8 18.8 18.5 17.8 18.5H6.2C5.2 18.5 4.3 17.8 4.2 16.8Z"
        fill={KAWAII_HONEY}
        fillOpacity="0.7"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <circle cx="12" cy="5.2" r="1.2" fill={KAWAII_PINK} stroke={KAWAII_INK} strokeWidth="1.3" />
      <circle cx="3.5" cy="7.2" r="1" fill={KAWAII_SKY} stroke={KAWAII_INK} strokeWidth="1.2" />
      <circle cx="20.5" cy="7.2" r="1" fill={KAWAII_MATCHA} stroke={KAWAII_INK} strokeWidth="1.2" />
      <path d="M7.5 15.5H16.5" stroke={KAWAII_INK} strokeWidth="1.5" />
    </svg>
  );
}

/**
 * Category Icon: Smiling Japanese Onigiri (Food)
 */
export function KawaiiFoodOnigiriIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <path
        d="M12 4.5C9.4 4.5 4.5 12.2 4.5 16.2C4.5 18.6 6.4 19.8 8.8 19.8H15.2C17.6 19.8 19.5 18.6 19.5 16.2C19.5 12.2 14.6 4.5 12 4.5Z"
        fill={KAWAII_CREAM}
        fillOpacity="0.9"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <rect x="8.8" y="15.2" width="6.4" height="4.6" rx="1" fill={KAWAII_INK} fillOpacity="0.75" />
      <circle cx="9.6" cy="11.8" r="0.8" fill={KAWAII_INK} />
      <circle cx="14.4" cy="11.8" r="0.8" fill={KAWAII_INK} />
      <circle cx="8" cy="13.2" r="1" fill={KAWAII_PINK} />
      <circle cx="16" cy="13.2" r="1" fill={KAWAII_PINK} />
    </svg>
  );
}

/**
 * Category Icon: Cozy Boba / Matcha Cafe Cup (Drink)
 */
export function KawaiiDrinkBobaIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <path d="M13.5 3.5L12.2 8" stroke={KAWAII_PINK} strokeWidth="2.2" />
      <path d="M6.5 8.5H17.5L16.2 19.2C16.1 20 15.4 20.5 14.6 20.5H9.4C8.6 20.5 7.9 20 7.8 19.2L6.5 8.5Z" fill={KAWAII_HONEY_SOFT} fillOpacity="0.7" stroke={KAWAII_INK} strokeWidth="1.8" />
      <path d="M5.5 8.5H18.5" stroke={KAWAII_INK} strokeWidth="1.8" />
      <circle cx="10" cy="17.5" r="1" fill={KAWAII_INK} />
      <circle cx="12.5" cy="18" r="1" fill={KAWAII_INK} />
      <circle cx="14.5" cy="17" r="1" fill={KAWAII_INK} />
    </svg>
  );
}

/**
 * Category Icon: Cute rounded Japanese train / tram (Transport)
 */
export function KawaiiTransportTrainIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <rect x="5.5" y="4.5" width="13" height="13.5" rx="3.5" fill={KAWAII_SKY} fillOpacity="0.5" stroke={KAWAII_INK} strokeWidth="1.8" />
      <rect x="8" y="7.5" width="8" height="4.5" rx="1.2" fill={KAWAII_CREAM} stroke={KAWAII_INK} strokeWidth="1.5" />
      <circle cx="8.8" cy="15" r="1" fill={KAWAII_HONEY} stroke={KAWAII_INK} strokeWidth="1.2" />
      <circle cx="15.2" cy="15" r="1" fill={KAWAII_HONEY} stroke={KAWAII_INK} strokeWidth="1.2" />
      <path d="M8.5 18L6.8 20.5M15.5 18L17.2 20.5" stroke={KAWAII_INK} strokeWidth="1.8" />
    </svg>
  );
}

/**
 * Category Icon: Cute pastel shopping tote with heart (Shopping)
 */
export function KawaiiShoppingBagIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <path d="M8.5 8V6.5C8.5 4.6 10 3.2 12 3.2C14 3.2 15.5 4.6 15.5 6.5V8" stroke={KAWAII_INK} strokeWidth="1.8" />
      <path d="M5.2 8.2H18.8L19.8 18.6C19.9 19.6 19.1 20.5 18 20.5H6C4.9 20.5 4.1 19.6 4.2 18.6L5.2 8.2Z" fill={KAWAII_PINK_SOFT} fillOpacity="0.65" stroke={KAWAII_INK} strokeWidth="1.8" />
      <path d="M12 16.5C12 16.5 9.8 15 9.8 13.5C9.8 12.7 10.4 12.1 11.1 12.1C11.6 12.1 11.9 12.4 12 12.7C12.1 12.4 12.4 12.1 12.9 12.1C13.6 12.1 14.2 12.7 14.2 13.5C14.2 15 12 16.5 12 16.5Z" fill={KAWAII_BERRY} />
    </svg>
  );
}

/**
 * Category Icon: Cozy house with chimney puff (Housing)
 */
export function KawaiiHousingHouseIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <path d="M4.5 11.5L12 5L19.5 11.5V19C19.5 19.8 18.8 20.5 18 20.5H6C5.2 20.5 4.5 19.8 4.5 19V11.5Z" fill={KAWAII_HONEY_SOFT} fillOpacity="0.55" stroke={KAWAII_INK} strokeWidth="1.8" />
      <rect x="10" y="14" width="4" height="6.5" rx="1.2" fill={KAWAII_PINK_SOFT} stroke={KAWAII_INK} strokeWidth="1.5" />
      <circle cx="17" cy="5.5" r="1.1" fill={KAWAII_SKY} />
    </svg>
  );
}

/**
 * Category Icon: Fluffy pastel heart with medical cross sparkle (Health)
 */
export function KawaiiHealthHeartIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <path
        d="M12 19.8C12 19.8 4.2 15 4.2 9.6C4.2 7 6.2 5 8.7 5C10.2 5 11.4 5.8 12 6.8C12.6 5.8 13.8 5 15.3 5C17.8 5 19.8 7 19.8 9.6C19.8 15 12 19.8 12 19.8Z"
        fill={KAWAII_PINK}
        fillOpacity="0.55"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path d="M12 9.5V14M9.8 11.75H14.2" stroke={KAWAII_INK} strokeWidth="1.7" />
    </svg>
  );
}

/**
 * Category Icon: Cute pastel game controller / ticket (Entertainment)
 */
export function KawaiiEntertainmentGameIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <path
        d="M6.5 8.5H17.5C19.4 8.5 20.8 10.2 20.5 12.2L19.8 16.5C19.6 18 18.2 19 16.8 18.6C15.9 18.4 15.2 17.6 14.6 16.5H9.4C8.8 17.6 8.1 18.4 7.2 18.6C5.8 19 4.4 18 4.2 16.5L3.5 12.2C3.2 10.2 4.6 8.5 6.5 8.5Z"
        fill={KAWAII_LAVENDER}
        fillOpacity="0.55"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path d="M8.5 11.5V14.5M7 13H10" stroke={KAWAII_INK} strokeWidth="1.6" />
      <circle cx="15" cy="12" r="0.9" fill={KAWAII_PINK} />
      <circle cx="16.8" cy="13.8" r="0.9" fill={KAWAII_HONEY} />
    </svg>
  );
}

/**
 * Category Icon: Japanese red/gold envelope with heart seal (Salary / Bonus)
 */
export function KawaiiSalaryEnvelopeIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <rect x="3.5" y="5.5" width="17" height="13" rx="2.5" fill={KAWAII_HONEY} fillOpacity="0.55" stroke={KAWAII_INK} strokeWidth="1.8" />
      <path d="M4.2 6.5L12 12.5L19.8 6.5" stroke={KAWAII_INK} strokeWidth="1.7" />
      <circle cx="12" cy="12.5" r="2.2" fill={KAWAII_PINK} stroke={KAWAII_INK} strokeWidth="1.3" />
    </svg>
  );
}

/**
 * Category Icon: Cute rising chart ribbon (Investment)
 */
export function KawaiiInvestmentChartIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <rect x="4" y="13.5" width="3.8" height="6.5" rx="1.2" fill={KAWAII_SKY} fillOpacity="0.65" stroke={KAWAII_INK} strokeWidth="1.6" />
      <rect x="10.1" y="10.2" width="3.8" height="9.8" rx="1.2" fill={KAWAII_MATCHA} fillOpacity="0.65" stroke={KAWAII_INK} strokeWidth="1.6" />
      <rect x="16.2" y="6.8" width="3.8" height="13.2" rx="1.2" fill={KAWAII_HONEY} fillOpacity="0.7" stroke={KAWAII_INK} strokeWidth="1.6" />
      <path d="M5 9.5L10.5 6.5L15 8L19.5 3.8" stroke={KAWAII_INK} strokeWidth="1.7" />
      <circle cx="19.5" cy="3.8" r="1.2" fill={KAWAII_PINK} />
    </svg>
  );
}

/**
 * Category Icon: Adorable gift box with ribbon bow (Gift)
 */
export function KawaiiGiftBoxIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <rect x="4" y="8.5" width="16" height="3.5" rx="1.2" fill={KAWAII_PINK_SOFT} fillOpacity="0.75" stroke={KAWAII_INK} strokeWidth="1.7" />
      <rect x="5.2" y="12" width="13.6" height="8.5" rx="2" fill={KAWAII_HONEY_SOFT} fillOpacity="0.6" stroke={KAWAII_INK} strokeWidth="1.8" />
      <path d="M12 8.5V20.5" stroke={KAWAII_PINK} strokeWidth="2.2" />
      <path d="M12 8.5C12 8.5 8.5 8.2 8.2 6.2C8 4.8 9.8 4.4 11 5.6L12 7L13 5.6C14.2 4.4 16 4.8 15.8 6.2C15.5 8.2 12 8.5 12 8.5Z" fill={KAWAII_PINK} stroke={KAWAII_INK} strokeWidth="1.5" />
    </svg>
  );
}

/**
 * Extra: Cozy Bank Building (Accounts)
 */
export function KawaiiBankBuildingIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <path d="M3.5 9.5L12 4.2L20.5 9.5H3.5Z" fill={KAWAII_SKY} fillOpacity="0.55" stroke={KAWAII_INK} strokeWidth="1.8" />
      <path d="M6.5 9.5V17.5M10.2 9.5V17.5M13.8 9.5V17.5M17.5 9.5V17.5" stroke={KAWAII_INK} strokeWidth="1.8" />
      <rect x="3.5" y="17.5" width="17" height="3" rx="1.2" fill={KAWAII_HONEY_SOFT} fillOpacity="0.7" stroke={KAWAII_INK} strokeWidth="1.7" />
      <circle cx="12" cy="7.3" r="0.9" fill={KAWAII_HONEY} />
    </svg>
  );
}

/**
 * Extra: Cute Pastel Credit Card (Accounts / Payment)
 */
export function KawaiiCreditCardIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <rect x="3.2" y="5.5" width="17.6" height="13" rx="2.8" fill={KAWAII_LAVENDER} fillOpacity="0.5" stroke={KAWAII_INK} strokeWidth="1.8" />
      <path d="M3.5 9.8H20.5" stroke={KAWAII_INK} strokeWidth="2" />
      <rect x="6.5" y="13.2" width="4" height="2.6" rx="0.8" fill={KAWAII_HONEY} stroke={KAWAII_INK} strokeWidth="1.3" />
      <circle cx="16.8" cy="14.5" r="1.2" fill={KAWAII_PINK} />
    </svg>
  );
}

/**
 * Extra: Cozy Cash Banknote (Accounts)
 */
export function KawaiiCashBillIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <rect x="3.2" y="6.2" width="17.6" height="11.6" rx="2.5" fill={KAWAII_MATCHA} fillOpacity="0.5" stroke={KAWAII_INK} strokeWidth="1.8" />
      <circle cx="12" cy="12" r="2.6" fill={KAWAII_HONEY} stroke={KAWAII_INK} strokeWidth="1.5" />
      <circle cx="6.5" cy="9.5" r="0.8" fill={KAWAII_INK} />
      <circle cx="17.5" cy="14.5" r="0.8" fill={KAWAII_INK} />
    </svg>
  );
}

/**
 * Extra: Cute Lock with Heart Keyhole (Login / Security)
 */
export function KawaiiLockHeartIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <path d="M8 10V7.5C8 5.3 9.8 3.5 12 3.5C14.2 3.5 16 5.3 16 7.5V10" stroke={KAWAII_INK} strokeWidth="1.8" />
      <rect x="5" y="10" width="14" height="10.5" rx="3" fill={KAWAII_PINK_SOFT} fillOpacity="0.6" stroke={KAWAII_INK} strokeWidth="1.8" />
      <circle cx="12" cy="14.5" r="1.3" fill={KAWAII_BERRY} stroke={KAWAII_INK} strokeWidth="1.3" />
      <path d="M12 15.8V17.6" stroke={KAWAII_INK} strokeWidth="1.6" />
    </svg>
  );
}

/**
 * Extra: Kawaii Shield with Check (Passkey / Admin / Security)
 */
export function KawaiiShieldCheckIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <path
        d="M12 3.5L18.8 6.2V11.5C18.8 15.8 15.8 19.2 12 20.6C8.2 19.2 5.2 15.8 5.2 11.5V6.2L12 3.5Z"
        fill={KAWAII_MATCHA}
        fillOpacity="0.45"
        stroke={KAWAII_INK}
        strokeWidth="1.8"
      />
      <path d="M9 12L11.2 14.2L15.4 9.8" stroke={KAWAII_INK} strokeWidth="1.9" />
    </svg>
  );
}

/**
 * Extra: Cozy Export Tray with upward arrow
 */
export function KawaiiExportTrayIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <path d="M4.5 14.5V17.8C4.5 19 5.5 20 6.7 20H17.3C18.5 20 19.5 19 19.5 17.8V14.5" stroke={KAWAII_INK} strokeWidth="1.8" />
      <path d="M12 4.5V14.5M8.5 8L12 4.5L15.5 8" stroke={KAWAII_INK} strokeWidth="1.8" />
      <circle cx="17.5" cy="6" r="1.1" fill={KAWAII_PINK} />
    </svg>
  );
}

/**
 * Extra: Cute Magnifying Glass with sparkle
 */
export function KawaiiSearchGlassIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <circle cx="10.8" cy="10.8" r="6.2" fill={KAWAII_SKY} fillOpacity="0.38" stroke={KAWAII_INK} strokeWidth="1.8" />
      <path d="M15.4 15.4L19.8 19.8" stroke={KAWAII_INK} strokeWidth="2.1" />
      <circle cx="9.2" cy="9.2" r="1" fill={KAWAII_HONEY} />
    </svg>
  );
}

/**
 * Extra: Cute Sakura Bulletin / Info Board
 */
export function KawaiiInfoBoardIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <rect x="4" y="4.5" width="16" height="15" rx="3" fill={KAWAII_HONEY_SOFT} fillOpacity="0.55" stroke={KAWAII_INK} strokeWidth="1.8" />
      <circle cx="12" cy="8.5" r="1" fill={KAWAII_PINK} stroke={KAWAII_INK} strokeWidth="1.2" />
      <path d="M12 11.5V15.8" stroke={KAWAII_INK} strokeWidth="2" />
      <circle cx="17.5" cy="6.2" r="1.4" fill={KAWAII_PINK} />
    </svg>
  );
}

/**
 * Extra: Upward Stock Trend Ribbon
 */
export function KawaiiTrendUpIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <path d="M4 16.5L9.5 11L13.5 14.5L20 7.5" stroke={KAWAII_INK} strokeWidth="2" />
      <path d="M15.5 7.5H20V12" stroke={KAWAII_INK} strokeWidth="2" />
      <circle cx="9.5" cy="11" r="1.4" fill={KAWAII_MATCHA} stroke={KAWAII_INK} strokeWidth="1.3" />
      <circle cx="20" cy="7.5" r="1.4" fill={KAWAII_HONEY} />
    </svg>
  );
}

/**
 * Extra: Dividend Leaf & Coin Icon
 */
export function KawaiiDividendCoinIcon({ size = 24, className, ...props }: KawaiiIconProps) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" xmlns="http://www.w3.org/2000/svg" className={className} {...STROKE_BASE} {...props}>
      <circle cx="10.5" cy="14" r="5.5" fill={KAWAII_HONEY} fillOpacity="0.65" stroke={KAWAII_INK} strokeWidth="1.8" />
      <path d="M10.5 11.8V16.2M9 13L10.5 14.5L12 13" stroke={KAWAII_INK} strokeWidth="1.4" />
      <path
        d="M14 9C14 5.8 16.8 3.8 20 4.2C20 7.4 17.2 9.4 14 9Z"
        fill={KAWAII_MATCHA}
        fillOpacity="0.8"
        stroke={KAWAII_INK}
        strokeWidth="1.6"
      />
    </svg>
  );
}

/**
 * Category Helper: Maps category keywords/names (EN / 繁體中文 / 简体中文 / 日本語) & transaction types to cute Kawaii SVG icons!
 */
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
