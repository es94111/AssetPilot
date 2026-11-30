'use client';

import React from 'react';

type BadgeProps = {
  variant?: 'income' | 'expense' | 'net' | 'default';
  children: React.ReactNode;
  className?: string;
};

const variantClasses = {
  income: 'bg-[var(--income-bg)] text-[var(--income)] border-[color-mix(in_srgb,var(--income)_18%,transparent)]',
  expense: 'bg-[var(--expense-bg)] text-[var(--expense)] border-[color-mix(in_srgb,var(--expense)_18%,transparent)]',
  net: 'bg-[var(--net-bg)] text-[var(--net)] border-[color-mix(in_srgb,var(--net)_18%,transparent)]',
  default: 'bg-[var(--surface-subtle)] text-[var(--text-secondary)] border-[var(--border)]',
};

export default function Badge({ variant = 'default', children, className = '' }: BadgeProps) {
  return (
    <span className={`inline-flex items-center gap-1 px-3 py-0.5 rounded-full border text-xs font-semibold tracking-[0.01em] ${variantClasses[variant]} ${className}`}>
      {children}
    </span>
  );
}
