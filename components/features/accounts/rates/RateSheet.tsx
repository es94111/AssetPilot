'use client';

import { useRef, useState } from 'react';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Field } from '@/components/ui/Field';
import { useToast } from '@/components/ui/Toast';
import { getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { currencyName } from '@/lib/currencyName';
import type { Rates } from '../model';
import { isGone, isUncertain, write } from '../save';
import { useWords } from '../words';

/**
 * 新增、修改或刪除一種幣別的匯率。一次只動一種，不會用舊的清單蓋掉別處剛改的。
 * 存同一個數字兩次結果相同，所以沒收到回應時再按一次就好。
 */
export function RateSheet({ currency, rates, autoUpdate, onClose }: { currency: string; rates: Rates['rates']; autoUpdate: boolean; onClose: () => void }) {
  const { t, reason } = useWords();
  const show = useToast();
  const [ledgerId] = useState(getActiveLedgerId);
  const known = rates.find((item) => item.currency === currency);
  const [code, setCode] = useState(currency);
  const [rate, setRate] = useState(known ? String(known.rateToTwd) : '');
  const [error, setError] = useState<{ field: 'code' | 'rate' | 'form'; text: string } | null>(null);
  const [busy, setBusy] = useState<'save' | 'delete' | null>(null);
  const [confirming, setConfirming] = useState(false);
  const form = useRef<HTMLFormElement>(null);

  async function run(kind: 'save' | 'delete') {
    if (busy) return;
    const value = Number(rate.replaceAll(',', ''));
    if (kind === 'save') {
      const wrong = !/^[A-Z]{3}$/.test(code) ? { field: 'code', text: t('ui.accounts.form.currencyBad') } as const
        : code === 'TWD' ? { field: 'code', text: t('ui.accounts.rates.twd') } as const
          : !(value > 0 && value < 1_000_000) ? { field: 'rate', text: t('ui.accounts.rates.bad') } as const : null;
      setError(wrong);
      if (wrong) { requestAnimationFrame(() => form.current?.querySelector<HTMLElement>('[aria-invalid]')?.focus()); return; }
    }
    setError(null);
    setBusy(kind);
    try {
      if (kind === 'save') await write('PUT', `/api/exchange-rates/${code}`, { rateToTwd: value }, ledgerId, (reply) => reply?.currency === code);
      // 已經不在的也算刪好了。
      else await write('DELETE', `/api/exchange-rates/${currency}`, undefined, ledgerId, (reply) => reply?.ok === true).catch((failure) => { if (!isGone(failure)) throw failure; });
      show(t(kind === 'save' ? 'ui.accounts.rates.saved' : 'ui.accounts.rates.deleted', { currency: kind === 'save' ? code : currency }), 'success');
      onClose();
    } catch (failure) {
      setError({ field: 'form', text: isUncertain(failure) ? t('ui.accounts.rates.unsure') : reason(failure) });
      setConfirming(false);
      setBusy(null);
    }
    notifyDataChanged('exchange-rates');
  }

  const name = currencyName(currency);
  return (
    <Dialog open onOpenChange={(open) => { if (!open && !busy) onClose(); }}>
      <DialogContent className="acct-dialog">
        <DialogHeader>
          <DialogTitle>{confirming ? t('ui.accounts.rates.deleteTitle', { name }) : known ? t('ui.accounts.rates.editTitle', { name }) : t('ui.accounts.rates.addTitle')}</DialogTitle>
          <DialogDescription>{t(confirming ? 'ui.accounts.rates.deleteBody' : autoUpdate ? 'ui.accounts.rates.manualAuto' : 'ui.accounts.rates.manual')}</DialogDescription>
        </DialogHeader>
        {!confirming && (
          <form id="rate-form" ref={form} noValidate onSubmit={(event) => { event.preventDefault(); void run('save'); }}>
            <fieldset disabled={busy !== null} className="acct-fields">
              {!known && (
                <Field
                  label={t('ui.add.currencyCode')} value={code} maxLength={3} autoCapitalize="characters" autoComplete="off" placeholder="USD" error={error?.field === 'code' ? error.text : undefined}
                  onChange={(event) => { setCode(event.target.value.toUpperCase().replace(/[^A-Z]/g, '')); setError(null); }}
                />
              )}
              <Field
                label={t('ui.accounts.rates.rate', { currency: code || t('ui.accounts.rates.foreign') })} value={rate} inputMode="decimal" autoComplete="off" placeholder="32.5" suffix="TWD" error={error?.field === 'rate' ? error.text : undefined}
                onChange={(event) => { setRate(event.target.value); setError(null); }}
              />
            </fieldset>
          </form>
        )}
        {error?.field === 'form' && <p role="alert" className="acct-error">{error.text}</p>}
        <DialogFooter>
          {confirming ? (
            <>
              <Button type="button" variant="outline" disabled={busy !== null} onClick={() => setConfirming(false)}>{t('common.cancel')}</Button>
              <Button type="button" variant="danger" loading={busy === 'delete'} onClick={() => run('delete')}>{t('ui.tx.del.confirm')}</Button>
            </>
          ) : (
            <>
              {known && <Button type="button" variant="destructive" className="sm:me-auto" disabled={busy !== null} onClick={() => setConfirming(true)}>{t('ui.tx.del.confirm')}</Button>}
              <Button type="button" variant="outline" disabled={busy !== null} onClick={onClose}>{t('common.cancel')}</Button>
              <Button type="submit" form="rate-form" loading={busy === 'save'}>{t('ui.accounts.form.save')}</Button>
            </>
          )}
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
