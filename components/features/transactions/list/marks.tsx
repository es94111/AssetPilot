'use client';

import { Image as Photo, ReceiptText } from 'lucide-react';
import { useT } from '@/components/i18n/I18nProvider';
import { Money } from '@/components/ui/Money';
import { cn } from '@/lib/utils';
import { isForeign, isTransfer, moneyKind, type Tx } from './model';

/** 有沒有發票、照片。圖示看得到，文字給報讀軟體。 */
export function Marks({ tx }: { tx: Tx }) {
  const { t } = useT();
  if (!tx.linkedInvoice && !tx.attachmentCount) return null;
  return (
    <span className="tx-marks">
      {tx.linkedInvoice && <><ReceiptText aria-hidden="true" strokeWidth={1.75} /><span className="sr-only">{t('ui.tx.hasInvoice')}</span></>}
      {!!tx.attachmentCount && <><Photo aria-hidden="true" strokeWidth={1.75} /><span className="sr-only">{t('ui.tx.hasPhotos', { count: tx.attachmentCount })}</span></>}
    </span>
  );
}

export function Label({ children, tone }: { children: string; tone?: 'warn' | 'tag' }) {
  return <span className={cn('tx-label', tone && `is-${tone}`)}>{children}</span>;
}

/** 名稱旁邊的小標：會影響怎麼看這筆錢的才放，最多一個自訂標籤，其餘寫「+2」。 */
export function Labels({ tx, today, tags = true }: { tx: Tx; today: string; tags?: boolean }) {
  const { t } = useT();
  const own = tags ? tx.tags ?? [] : [];
  return (
    <>
      {tx.date > today && <Label tone="warn">{t('ui.tx.future')}</Label>}
      {tx.excludeFromStats && <Label>{t('ui.tx.excluded')}</Label>}
      {tx.isFxFee && <Label>{t('ui.tx.fee')}</Label>}
      {(tx.aiCreated || tx.noteAiModified) && <Label>{t(tx.aiCreated ? 'ui.tx.byAi' : 'ui.tx.noteByAi')}</Label>}
      {own[0] && <Label tone="tag">{own[0].name}</Label>}
      {own.length > 1 && <Label tone="tag">{`+${own.length - 1}`}</Label>}
    </>
  );
}

/** signed：只看一個帳戶時，轉帳要看得出是轉出還是轉入。 */
type AmountProps = { tx: Tx; signed: boolean };
const transferSign = (tx: Tx, value: Tx['amount'] | undefined) => (tx.type === 'transfer_out' ? -1 : 1) * Math.abs(Number(value));

export function Amount({ tx, signed }: AmountProps) {
  if (signed && isTransfer(tx)) return <Money value={transferSign(tx, tx.amount)} sign="always" className="text-text2" />;
  return <Money value={tx.amount} kind={moneyKind(tx)} />;
}

/** 金額下面的小字：原幣金額，或報表分類分到的部分。 */
export function AmountDetail({ tx, signed }: AmountProps) {
  const { t } = useT();
  const part = tx.reportCategoryAmount;
  if (part != null && part !== Number(tx.amount)) return <>{t('ui.tx.partOfCategory')} <Money value={part} /></>;
  if (isForeign(tx) && signed && isTransfer(tx)) return <Money value={transferSign(tx, tx.originalAmount)} currency={tx.currency} sign="always" className="text-text2" />;
  if (isForeign(tx)) return <Money value={tx.originalAmount} currency={tx.currency} kind={moneyKind(tx)} className="text-text2" />;
  return null;
}
export const hasAmountDetail = (tx: Tx) => isForeign(tx) || (tx.reportCategoryAmount != null && tx.reportCategoryAmount !== Number(tx.amount));
