import { Children, type ReactNode } from 'react';
import { cn } from '@/lib/utils';

/**
 * 票券：接下來要付的錢、快速記帳的確認。每個 <TicketPart> 是一段，段落之間是撕線與缺口。
 * 段落可以有不同高度。一般清單用 <Card> 加 <Row>。
 */
export function Ticket({ children, className }: { children: ReactNode; className?: string }) {
  return <div className={cn('ui-ticket min-w-0', className)}>{Children.toArray(children)}</div>;
}

/** 票券的一段。預設左右內距 20。 */
export function TicketPart({ children, className }: { children: ReactNode; className?: string }) {
  return <div className={cn('ui-ticket-part px-5 py-3.5', className)}>{children}</div>;
}
