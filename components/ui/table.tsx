"use client"

import * as React from "react"

import { cn } from "@/lib/utils"

type TableScrollAreaProps = React.ComponentPropsWithoutRef<"div"> & {
  label: string
}

function TableScrollArea({ children, className, label, ...props }: TableScrollAreaProps) {
  const ref = React.useRef<HTMLDivElement>(null)
  const [overflows, setOverflows] = React.useState(false)

  React.useLayoutEffect(() => {
    const region = ref.current
    if (!region) return

    const check = () => setOverflows(region.scrollWidth > region.clientWidth + 1)
    const observer = new ResizeObserver(check)
    observer.observe(region)
    if (region.firstElementChild) observer.observe(region.firstElementChild)
    check()
    return () => observer.disconnect()
  }, [])

  return (
    <div
      {...props}
      ref={ref}
      tabIndex={overflows ? 0 : undefined}
      role={overflows ? "region" : undefined}
      aria-label={overflows ? label : undefined}
      className={cn("max-w-full overflow-x-auto focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-focus", className)}
    >
      {children}
    </div>
  )
}

function Table({ className, scrollLabel, ...props }: React.ComponentProps<"table"> & { scrollLabel: string }) {
  return (
    <TableScrollArea
      label={scrollLabel}
      data-slot="table-container"
      className="relative w-full rounded-card"
    >
      <table
        data-slot="table"
        className={cn("w-full caption-bottom text-sm", className)}
        {...props}
      />
    </TableScrollArea>
  )
}

function TableHeader({ className, ...props }: React.ComponentProps<"thead">) {
  return (
    <thead
      data-slot="table-header"
      className={cn("[&_tr]:border-b [&_tr]:border-line bg-surface2", className)}
      {...props}
    />
  )
}

/** 列高至少 52。設在列而不是格子上，格子用 flex 排按鈕時才不會被擠出去。 */
function TableBody({ className, ...props }: React.ComponentProps<"tbody">) {
  return (
    <tbody
      data-slot="table-body"
      className={cn("[&_tr]:h-row-desktop [&_tr:last-child]:border-0", className)}
      {...props}
    />
  )
}

function TableFooter({ className, ...props }: React.ComponentProps<"tfoot">) {
  return (
    <tfoot
      data-slot="table-footer"
      className={cn(
        "border-t border-line bg-surface2 font-semibold [&>tr]:last:border-b-0",
        className
      )}
      {...props}
    />
  )
}

function TableRow({ className, ...props }: React.ComponentProps<"tr">) {
  return (
    <tr
      data-slot="table-row"
      className={cn(
        "border-b border-line transition-colors hover:bg-surface2/60 has-aria-expanded:bg-accent-soft data-[state=selected]:bg-accent-soft",
        className
      )}
      {...props}
    />
  )
}

/** 表頭 40 高、小字。列高 52，和交易清單相同。 */
function TableHead({ className, ...props }: React.ComponentProps<"th">) {
  return (
    <th
      data-slot="table-head"
      className={cn(
        "h-10 px-3 text-start align-middle text-xs font-semibold whitespace-nowrap text-text2 [&:has([role=checkbox])]:pr-0",
        className
      )}
      {...props}
    />
  )
}

function TableCell({ className, ...props }: React.ComponentProps<"td">) {
  return (
    <td
      data-slot="table-cell"
      className={cn(
        "px-3 py-2 align-middle whitespace-nowrap tabular-nums [&:has([role=checkbox])]:pr-0",
        className
      )}
      {...props}
    />
  )
}

function TableCaption({
  className,
  ...props
}: React.ComponentProps<"caption">) {
  return (
    <caption
      data-slot="table-caption"
      className={cn("mt-4 text-sm text-text2", className)}
      {...props}
    />
  )
}

export {
  Table,
  TableScrollArea,
  TableHeader,
  TableBody,
  TableFooter,
  TableHead,
  TableRow,
  TableCell,
  TableCaption,
}
