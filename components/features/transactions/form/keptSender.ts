import { createTransactionSender, type CreateOptions } from './createTransaction';

type Sender = ReturnType<typeof createTransactionSender>;
const senders = new Map<string, Sender>();

/**
 * 同一筆銀行明細、同一張發票，在這一頁打開期間都用同一個識別碼。沒收到回應時帳上可能已經有了，
 * 關掉表單再打開來存，伺服器才認得是同一筆，不會記成兩筆。
 */
export function keptSender(source: string, options: CreateOptions): Sender {
  let sender = senders.get(source);
  if (!sender) { sender = createTransactionSender(options); senders.set(source, sender); }
  return sender;
}
/** 那一筆已經復原（刪掉）了，再記就是新的一筆。 */
export const forgetSender = (source: string) => { senders.delete(source); };
