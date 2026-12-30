import type { ComponentProps } from 'react';
import { Button } from '@/components/ui/button';
import { cn } from '@/lib/utils';

/** 圖檔由 Apple 的 Sign in with Apple 官方按鈕端點產生。 */
export function AppleButton({ className, children, loading, ...props }: ComponentProps<typeof Button>) {
  return (
    <Button {...props} loading={loading} className={cn(
      'overflow-hidden border-0 bg-black text-white hover:bg-black dark:bg-white dark:text-black dark:hover:bg-white',
      className,
    )}>
      {!loading && <>
        <img src="/icons/apple-sign-in-black.png" alt="" className="absolute inset-0 size-full object-cover dark:hidden" />
        <img src="/icons/apple-sign-in-white.png" alt="" className="absolute inset-0 hidden size-full object-cover dark:block" />
      </>}
      <span className="sr-only">{children}</span>
    </Button>
  );
}
