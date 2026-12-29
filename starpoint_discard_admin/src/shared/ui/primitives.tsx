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
      className={`rounded-card bg-surface p-5 ${className}`}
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
    default: 'text-text-primary',
    success: 'text-success',
    warning: 'text-warning',
    danger: 'text-danger',
  }[tone];

  return (
    <div className="rounded-card bg-surface p-5">
      <p className="text-xs uppercase tracking-wide text-text-tertiary">
        {label}
      </p>
      <p className={`mt-2 text-3xl font-extrabold tabular-nums ${toneClass}`}>{value}</p>
      {hint && (
        <p className="mt-1 text-xs text-text-secondary">{hint}</p>
      )}
    </div>
  );
}

const BADGE_TONES: Record<string, string> = {
  pending: 'bg-warning/15 text-warning',
  processing: 'bg-warning/15 text-warning',
  requested: 'bg-warning/15 text-warning',
  in_review: 'bg-warning/15 text-warning',
  open: 'bg-warning/15 text-warning',
  claimed: 'bg-info/15 text-info',
  en_route: 'bg-info/15 text-info',
  arrived: 'bg-info/15 text-info',
  collecting: 'bg-info/15 text-info',
  in_progress: 'bg-info/15 text-info',
  completed: 'bg-success/15 text-success',
  approved: 'bg-success/15 text-success',
  paid: 'bg-success/15 text-success',
  resolved: 'bg-success/15 text-success',
  cancelled: 'bg-danger/15 text-danger',
  failed: 'bg-danger/15 text-danger',
  rejected: 'bg-danger/15 text-danger',
  suspended: 'bg-danger/15 text-danger',
};

export function Badge({ value }: { value: string }) {
  const tone =
    BADGE_TONES[value] ??
    'bg-surface-raised text-text-secondary';
  return (
    <span className={`inline-block rounded-pill px-2 py-1 text-xs font-medium ${tone}`}>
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
      <p className="py-10 text-center text-sm text-text-secondary">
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
          <tr className="border-b border-divider text-left">
            {headers.map((header) => (
              <th
                key={header}
                className="px-3 py-2 text-xs font-semibold uppercase tracking-wide text-text-tertiary"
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
  return <tr className="border-b border-divider hover:bg-surface-raised">{children}</tr>;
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
        muted ? 'text-text-secondary' : ''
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
        <p className="mt-1 text-sm text-text-secondary">{description}</p>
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
