import { localeTag } from '@/lib/i18n/localeTag';

export function formatLedgerAmount(value: number | string, locale: string, currency = 'TWD') {
  const number = Number(value);
  const amount = Number.isFinite(number) ? number : 0;
  const code = currency.trim().toUpperCase();
  const symbol = code === 'TWD' ? 'NT$' : code;
  const fractionDigits = code === 'TWD' ? 0 : 2;
  const magnitude = Math.abs(amount).toLocaleString(localeTag(locale), {
    minimumFractionDigits: fractionDigits,
    maximumFractionDigits: fractionDigits,
  });

  const negative = amount < 0 || Object.is(amount, -0);
  return `${negative ? '-' : ''}${symbol} ${magnitude}`;
}

export function formatLedgerEntry({
  amount,
  originalAmount,
  currency,
  incoming,
  locale,
}: {
  amount: number | string;
  originalAmount?: number | string | null;
  currency?: string;
  incoming: boolean;
  locale: string;
}) {
  const signed = (value: number | string, code = 'TWD') => {
    const magnitude = Math.abs(Number(value));
    const formatted = formatLedgerAmount(incoming ? magnitude : -magnitude, locale, code);
    return incoming ? `+${formatted}` : formatted;
  };

  const originalValue = Number(originalAmount);
  const originalCurrency = currency?.trim().toUpperCase();
  return {
    amount: signed(amount),
    original: originalCurrency && originalCurrency !== 'TWD' && originalValue > 0
      ? signed(originalValue, originalCurrency)
      : null,
  };
}
