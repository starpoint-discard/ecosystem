import type { ReactNode } from 'react';

/** Shared presentation pieces, so every admin screen reads the same way. */

export function Card({
  title,
  action,
  children,
  className = '',
}: {
  title?: string;
  action?: ReactNode;
  children: ReactNode;
  className?: string;
}) {
  return (
    <section
      className={`rounded-[15px] bg-[var(--spd-color-surface)] p-5 ${className}`}
    >
      {(title || action) && (
        <header className="mb-4 flex items-center justify-between gap-4">
          {title && <h2 className="text-lg font-semibold">{title}</h2>}
          {action}
        </header>
      )}
      {children}
    </section>
  );
}

/** Headline number for the dashboard. */
export function Stat({
  label,
  value,
  hint,
  tone = 'default',
}: {
  label: string;
  value: string | number;
  hint?: string;
  tone?: 'default' | 'success' | 'warning' | 'danger';
}) {
  const toneClass = {
    default: 'text-[var(--spd-color-text-primary)]',
    success: 'text-[var(--spd-color-success)]',
    warning: 'text-[var(--spd-color-warning)]',
    danger: 'text-[var(--spd-color-danger)]',
  }[tone];

  return (
    <div className="rounded-[15px] bg-[var(--spd-color-surface)] p-5">
      <p className="text-xs uppercase tracking-wide text-[var(--spd-color-text-tertiary)]">
        {label}
      </p>
      <p className={`mt-2 text-3xl font-extrabold tabular-nums ${toneClass}`}>{value}</p>
      {hint && (
        <p className="mt-1 text-xs text-[var(--spd-color-text-secondary)]">{hint}</p>
      )}
    </div>
  );
}

const BADGE_TONES: Record<string, string> = {
  pending: 'bg-[var(--spd-color-warning)]/15 text-[var(--spd-color-warning)]',
  processing: 'bg-[var(--spd-color-warning)]/15 text-[var(--spd-color-warning)]',
  requested: 'bg-[var(--spd-color-warning)]/15 text-[var(--spd-color-warning)]',
  in_review: 'bg-[var(--spd-color-warning)]/15 text-[var(--spd-color-warning)]',
  open: 'bg-[var(--spd-color-warning)]/15 text-[var(--spd-color-warning)]',
  claimed: 'bg-[var(--spd-color-info)]/15 text-[var(--spd-color-info)]',
  en_route: 'bg-[var(--spd-color-info)]/15 text-[var(--spd-color-info)]',
  arrived: 'bg-[var(--spd-color-info)]/15 text-[var(--spd-color-info)]',
  collecting: 'bg-[var(--spd-color-info)]/15 text-[var(--spd-color-info)]',
  in_progress: 'bg-[var(--spd-color-info)]/15 text-[var(--spd-color-info)]',
  completed: 'bg-[var(--spd-color-success)]/15 text-[var(--spd-color-success)]',
  approved: 'bg-[var(--spd-color-success)]/15 text-[var(--spd-color-success)]',
  paid: 'bg-[var(--spd-color-success)]/15 text-[var(--spd-color-success)]',
  resolved: 'bg-[var(--spd-color-success)]/15 text-[var(--spd-color-success)]',
  cancelled: 'bg-[var(--spd-color-danger)]/15 text-[var(--spd-color-danger)]',
  failed: 'bg-[var(--spd-color-danger)]/15 text-[var(--spd-color-danger)]',
  rejected: 'bg-[var(--spd-color-danger)]/15 text-[var(--spd-color-danger)]',
  suspended: 'bg-[var(--spd-color-danger)]/15 text-[var(--spd-color-danger)]',
};

export function Badge({ value }: { value: string }) {
  const tone =
    BADGE_TONES[value] ??
    'bg-white/10 text-[var(--spd-color-text-secondary)]';
  return (
    <span className={`inline-block rounded-[9px] px-2 py-1 text-xs font-medium ${tone}`}>
      {value.replace(/_/g, ' ')}
    </span>
  );
}

export function Table({
  headers,
  children,
  empty,
}: {
  headers: string[];
  children: ReactNode;
  empty?: string;
}) {
  const hasRows = Array.isArray(children) ? children.length > 0 : Boolean(children);

  if (!hasRows && empty) {
    return (
      <p className="py-10 text-center text-sm text-[var(--spd-color-text-secondary)]">
        {empty}
      </p>
    );
  }

  return (
    // A table must never make the page scroll sideways, so it scrolls inside
    // its own container.
    <div className="overflow-x-auto">
      <table className="w-full min-w-[640px] border-collapse text-sm">
        <thead>
          <tr className="border-b border-white/10 text-left">
            {headers.map((header) => (
              <th
                key={header}
                className="px-3 py-2 text-xs font-semibold uppercase tracking-wide text-[var(--spd-color-text-tertiary)]"
              >
                {header}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>{children}</tbody>
      </table>
    </div>
  );
}

export function Row({ children }: { children: ReactNode }) {
  return <tr className="border-b border-white/5 hover:bg-white/5">{children}</tr>;
}

export function Cell({
  children,
  muted = false,
}: {
  children: ReactNode;
  muted?: boolean;
}) {
  return (
    <td
      className={`px-3 py-3 align-middle ${
        muted ? 'text-[var(--spd-color-text-secondary)]' : ''
      }`}
    >
      {children}
    </td>
  );
}

export function PageHeader({ title, description }: { title: string; description?: string }) {
  return (
    <header className="mb-6">
      <h1 className="text-2xl font-extrabold">{title}</h1>
      {description && (
        <p className="mt-1 text-sm text-[var(--spd-color-text-secondary)]">{description}</p>
      )}
    </header>
  );
}

/** GHS is the only currency the service trades in. */
export const money = (amount: number | string | null | undefined) =>
  `GHS ${Number(amount ?? 0).toFixed(2)}`;

export const shortDate = (iso: string | null | undefined) =>
  iso
    ? new Date(iso).toLocaleDateString('en-GB', {
        day: '2-digit',
        month: 'short',
        year: 'numeric',
      })
    : '';

export const dateTime = (iso: string | null | undefined) =>
  iso
    ? new Date(iso).toLocaleString('en-GB', {
        day: '2-digit',
        month: 'short',
        hour: '2-digit',
        minute: '2-digit',
      })
    : '';
