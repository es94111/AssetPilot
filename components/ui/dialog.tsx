"use client"

import * as React from "react"
import { Dialog as DialogPrimitive } from "@base-ui/react/dialog"

import { cn } from "@/lib/utils"
import { Button } from "@/components/ui/button"
import { popupBox, usePresence } from "@/components/ui/Presence"
import { isInsideToast } from "@/components/ui/Toast"
import { useT } from "@/components/i18n/I18nProvider"
import { XIcon } from "lucide-react"

// Base UI owns focus restoration, Escape handling and aria-modal semantics.
// Keep the wrapper small so every feature uses the same interaction contract.
type DialogRootProps = {
  children?: React.ReactNode
  open?: boolean
  defaultOpen?: boolean
  onOpenChange?: (open: boolean) => void
}

/** 需要馬上回答的小視窗：確認刪除、短表單。看明細或長表單用 <Sheet>。 */
function Dialog({ onOpenChange, open, ...props }: DialogRootProps) {
  const presence = usePresence(open)
  return (
    <DialogPrimitive.Root
      data-slot="dialog"
      onOpenChange={(open: boolean, details: { event: Event; cancel: () => void }) => {
        // 按通知上的「復原」不算點到外面。
        if (!open && isInsideToast(details.event.target)) details.cancel()
        else onOpenChange?.(open)
      }}
      {...(open === undefined ? null : presence)}
      {...props}
    />
  )
}

type AsChildProps = { asChild?: boolean; children?: React.ReactNode }
type PrimitiveProps = React.ComponentPropsWithoutRef<'div'> & { render?: React.ReactElement<any> }

function DialogTrigger({ asChild, children, ...props }: PrimitiveProps & AsChildProps) {
  if (asChild && React.isValidElement(children)) {
    return <DialogPrimitive.Trigger data-slot="dialog-trigger" render={children as React.ReactElement<any>} {...props} />
  }
  return <DialogPrimitive.Trigger data-slot="dialog-trigger" {...props}>{children}</DialogPrimitive.Trigger>
}

function DialogPortal({ children }: { children?: React.ReactNode }) {
  return <DialogPrimitive.Portal data-slot="dialog-portal">{children}</DialogPrimitive.Portal>
}

function DialogClose({ asChild, children, ...props }: PrimitiveProps & AsChildProps) {
  if (asChild && React.isValidElement(children)) {
    return <DialogPrimitive.Close data-slot="dialog-close" render={children as React.ReactElement<any>} {...props} />
  }
  return <DialogPrimitive.Close data-slot="dialog-close" {...props}>{children}</DialogPrimitive.Close>
}

function DialogOverlay({
  className,
  ...props
}: React.ComponentPropsWithoutRef<'div'>) {
  return (
    <DialogPrimitive.Backdrop
      data-slot="dialog-overlay"
      className={cn("ui-scrim", className)}
      {...props}
    />
  )
}

function DialogContent({
  className,
  children,
  showCloseButton = true,
  closeLabel,
  ...props
}: React.ComponentPropsWithoutRef<typeof DialogPrimitive.Popup> & {
  showCloseButton?: boolean
  closeLabel?: string
}) {
  const { t } = useT()

  return (
    <DialogPortal>
      <DialogOverlay />
      <DialogPrimitive.Popup
        data-slot="dialog-content"
        render={popupBox}
        className={cn(
          "ui-dialog fixed top-1/2 left-1/2 z-50 grid max-h-[calc(100dvh-2rem)] w-full max-w-[calc(100%-2rem)] -translate-x-1/2 -translate-y-1/2 gap-4 overflow-y-auto rounded-sheet bg-raised p-5 text-sm text-text shadow-float outline-none dark:border dark:border-line sm:max-w-sm",
          className
        )}
        {...props}
      >
        {children}
        {showCloseButton && (
          <DialogPrimitive.Close
            data-slot="dialog-close"
            aria-label={closeLabel ?? t("common.close")}
            render={
              <Button
                variant="ghost"
                className="absolute top-2 end-2"
                size="icon-sm"
              />
            }
          >
            <XIcon aria-hidden="true" />
          </DialogPrimitive.Close>
        )}
      </DialogPrimitive.Popup>
    </DialogPortal>
  )
}

function DialogHeader({ className, ...props }: React.ComponentProps<"div">) {
  return <div data-slot="dialog-header" className={cn("flex flex-col gap-2", className)} {...props} />
}

function DialogFooter({
  className,
  showCloseButton = false,
  closeLabel = "Close",
  children,
  ...props
}: React.ComponentProps<"div"> & {
  showCloseButton?: boolean
  closeLabel?: string
}) {
  return (
    <div
      data-slot="dialog-footer"
      className={cn(
        "flex flex-col-reverse gap-2 pt-1 sm:flex-row sm:justify-end",
        className
      )}
      {...props}
    >
      {children}
      {showCloseButton && (
        <DialogPrimitive.Close render={<Button variant="outline" />}>
          {closeLabel}
        </DialogPrimitive.Close>
      )}
    </div>
  )
}

function DialogTitle({ className, ...props }: React.ComponentPropsWithoutRef<'div'>) {
  return <DialogPrimitive.Title data-slot="dialog-title" className={cn("type-section pe-10", className)} {...props} />
}

function DialogDescription({ className, ...props }: React.ComponentPropsWithoutRef<'div'>) {
  return <DialogPrimitive.Description data-slot="dialog-description" className={cn("type-body text-text2 *:[a]:underline *:[a]:underline-offset-3 *:[a]:hover:text-text", className)} {...props} />
}

export {
  Dialog,
  DialogClose,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogOverlay,
  DialogPortal,
  DialogTitle,
  DialogTrigger,
}
