import * as React from "react"
import { Button as ButtonPrimitive } from "@base-ui/react/button"
import { cva, type VariantProps } from "class-variance-authority"
import { Check, LoaderCircle } from "lucide-react"

import { cn } from "@/lib/utils"

// 看起來 44 高。手指操作時，上下左右再多 2px 感應範圍，合計 48。
const variants = cva(
  "group/button relative inline-flex shrink-0 items-center justify-center rounded-control border border-transparent bg-clip-padding text-[0.9375rem] leading-5 font-semibold whitespace-nowrap transition-[background-color,border-color,color,scale] duration-[var(--m-press)] select-none pointer-coarse:after:absolute pointer-coarse:after:-inset-[3px] active:not-aria-[haspopup]:scale-[0.98] disabled:pointer-events-none disabled:opacity-50 aria-disabled:pointer-events-none aria-disabled:opacity-50 aria-invalid:border-danger [&_svg]:pointer-events-none [&_svg]:shrink-0 [&_svg:not([class*='size-'])]:size-[1.125rem]",
  {
    variants: {
      variant: {
        // 實心：一個畫面只放一顆，給最主要的動作。
        default: "bg-accent text-on-accent hover:bg-[color-mix(in_srgb,var(--accent)_88%,var(--text))]",
        // 外框：一般動作。
        outline: "border-line-strong bg-surface text-text hover:bg-surface2 aria-expanded:bg-surface2",
        // 淡紫底：需要比外框明顯一點時。
        secondary: "bg-accent-soft text-accent-text hover:bg-[color-mix(in_srgb,var(--accent)_16%,var(--accent-soft))] aria-expanded:bg-[color-mix(in_srgb,var(--accent)_16%,var(--accent-soft))]",
        // 文字：取消、次要動作。
        ghost: "text-text2 hover:bg-surface2 hover:text-text aria-expanded:bg-surface2 aria-expanded:text-text",
        // 危險：真的會刪除或無法復原的最後一步。
        danger: "bg-danger-solid text-on-danger hover:bg-[color-mix(in_srgb,var(--danger-solid)_88%,black)]",
        // 淡紅底：打開刪除確認的那顆按鈕。
        destructive: "border-[color-mix(in_srgb,var(--danger)_24%,transparent)] bg-danger-soft text-danger hover:bg-[color-mix(in_srgb,var(--danger)_14%,var(--danger-soft))]",
        link: "text-accent-text underline-offset-4 hover:underline",
      },
      size: {
        default: "min-h-11 gap-2 px-4 py-2",
        xs: "min-h-11 gap-1 px-3 text-xs [&_svg:not([class*='size-'])]:size-3.5",
        sm: "min-h-11 gap-1.5 px-3.5 text-[0.8125rem] [&_svg:not([class*='size-'])]:size-4",
        lg: "min-h-13 gap-2 px-6 text-base",
        icon: "size-11 [&_svg:not([class*='size-'])]:size-5",
        "icon-xs": "size-11 [&_svg:not([class*='size-'])]:size-3.5",
        "icon-sm": "size-11 [&_svg:not([class*='size-'])]:size-4",
        "icon-lg": "size-12 [&_svg:not([class*='size-'])]:size-6",
      },
    },
    defaultVariants: {
      variant: "default",
      size: "default",
    },
  }
)

/** 給連結用的按鈕樣式。經過 cn 合併，外框款的框線才不會被預設的透明框線蓋掉。 */
const buttonVariants = (options?: Parameters<typeof variants>[0]) => cn(variants(options))

type ButtonProps = React.ComponentPropsWithoutRef<"button"> & VariantProps<typeof variants> & {
  /** 送出中：顯示轉圈並擋住重複按，寬度與焦點都不變。 */
  loading?: boolean
  /** 做好了：轉圈換成勾。視窗正在關、或連續記帳時看得到一下，文字不變。又在送出時先轉圈。 */
  done?: boolean
}

/** 做動作用按鈕；換頁用 <Link className={buttonVariants(...)}>。 */
function Button({
  className,
  variant = "default",
  size = "default",
  loading = false,
  done = false,
  onClick,
  children,
  ...props
}: ButtonProps) {
  return (
    <ButtonPrimitive
      data-slot="button"
      className={cn(buttonVariants({ variant, size, className }))}
      aria-busy={loading || undefined}
      aria-disabled={loading || undefined}
      onClick={loading ? (event: React.MouseEvent) => event.preventDefault() : onClick}
      {...props}
    >
      {loading || done ? (
        <>
          {/* 文字變透明而不是藏起來：寬度不變，報讀軟體也還讀得到按鈕的名稱。 */}
          <span className="contents text-transparent">{children}</span>
          {loading ? <LoaderCircle aria-hidden="true" className="absolute size-5 animate-spin" /> : <Check aria-hidden="true" className="ui-done absolute size-5" />}
        </>
      ) : children}
    </ButtonPrimitive>
  )
}

type IconButtonProps = Omit<ButtonProps, "children" | "size" | "aria-label"> & {
  /** 按鈕的名稱，會被報讀，滑鼠停留時也看得到。 */
  label: string
  /** lucide 圖示元素。 */
  icon: React.ReactNode
  size?: "icon" | "icon-lg"
}

/** 只有圖示的按鈕。看得懂圖示才用，否則用有文字的 <Button>。 */
function IconButton({ label, icon, variant = "ghost", size = "icon", ...props }: IconButtonProps) {
  return <Button type="button" aria-label={label} title={label} variant={variant} size={size} {...props}>{icon}</Button>
}

export { Button, IconButton, buttonVariants }
export type { ButtonProps, IconButtonProps }
