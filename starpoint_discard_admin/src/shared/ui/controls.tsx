'use client';

import type { ButtonHTMLAttributes, InputHTMLAttributes, ReactNode, SelectHTMLAttributes, TextareaHTMLAttributes } from 'react';
import { Loader2 } from 'lucide-react';

import { cn } from './cn';

type Variant = 'primary' | 'secondary' | 'ghost' | 'danger';
type Size = 'sm' | 'md';

const VARIANTS: Record<Variant, string> = {
  primary:
    'bg-primary text-primary-text hover:brightness-110 disabled:bg-surface-raised disabled:text-text-tertiary',
  secondary:
    'border border-border-strong text-text-primary hover:bg-surface-raised disabled:text-text-tertiary',
  ghost: 'text-text-secondary hover:bg-surface-raised hover:text-text-primary',
  danger:
    'bg-danger text-text-inverse hover:brightness-110 disabled:bg-surface-raised disabled:text-text-tertiary',
};

const SIZES: Record<Size, string> = {
  sm: 'h-8 px-3 text-xs',
  // 36px is the smallest comfortable target for a console used all day with a
  // mouse. Touch targets on the mobile layout come from the row, not the button.
  md: 'h-9 px-4 text-sm',
};

export function Button({
  variant = 'secondary',
  size = 'md',
  loading = false,
  icon,
  className,
  children,
  disabled,
  ...rest
}: {
  variant?: Variant;
  size?: Size;
  loading?: boolean;
  icon?: ReactNode;
} & ButtonHTMLAttributes<HTMLButtonElement>) {
  return (
    <button
      {...rest}
      disabled={disabled || loading}
      className={cn(
        'inline-flex items-center justify-center gap-2 rounded-control font-medium transition',
        'disabled:cursor-not-allowed',
        VARIANTS[variant],
        SIZES[size],
        className,
      )}
    >
      {loading ? <Loader2 className="size-4 animate-spin" aria-hidden /> : icon}
      {children}
    </button>
  );
}

/** A labelled control. The label is a real `label`, so clicking it focuses. */
export function Field({
  label,
  hint,
  error,
  children,
  className,
}: {
  label: string;
  hint?: string;
  error?: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <label className={cn('block', className)}>
      <span className="mb-1 block text-xs font-semibold uppercase tracking-wide text-text-tertiary">
        {label}
      </span>
      {children}
      {error ? (
        <span role="alert" className="mt-1 block text-xs text-danger">
          {error}
        </span>
      ) : (
        hint && <span className="mt-1 block text-xs text-text-tertiary">{hint}</span>
      )}
    </label>
  );
}

const CONTROL =
  'w-full rounded-control border border-border bg-surface-sunken px-3 py-2 text-sm text-text-primary ' +
  'placeholder:text-text-tertiary focus:border-primary focus:outline-none disabled:opacity-60';

export function Input({ className, ...rest }: InputHTMLAttributes<HTMLInputElement>) {
  return <input {...rest} className={cn(CONTROL, className)} />;
}

export function Textarea({
  className,
  ...rest
}: TextareaHTMLAttributes<HTMLTextAreaElement>) {
  return <textarea {...rest} className={cn(CONTROL, 'min-h-28 resize-y', className)} />;
}

export function Select({
  className,
  children,
  ...rest
}: SelectHTMLAttributes<HTMLSelectElement>) {
  return (
    <select {...rest} className={cn(CONTROL, 'appearance-none pr-8', className)}>
      {children}
    </select>
  );
}
