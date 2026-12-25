import type { ReactNode } from 'react';
import { EntryTicketPage, TicketPart } from '@/components/public/EntryFrame';

/** App 登入時短暫經過的畫面。message 會跟著進度換，報讀軟體聽得到。 */
export function AppCallbackStatus({ title, message, children }: { title: string; message: string; children?: ReactNode }) {
  return (
    <EntryTicketPage footer={false}>
      <TicketPart className="p-6 text-center">
        <h1 className="type-title">{title}</h1>
        {message && <p role="status" aria-live="polite" className="type-body mt-2 text-text2">{message}</p>}
        {children}
      </TicketPart>
    </EntryTicketPage>
  );
}
