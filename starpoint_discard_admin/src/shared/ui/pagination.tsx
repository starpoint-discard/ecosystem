'use client';

import { usePathname, useRouter, useSearchParams } from 'next/navigation';

import { Button } from './controls';

/**
 * Pages a list.
 *
 * Nothing in this console paged. Every page carried a hard limit instead: 200
 * pickups, 200 users, 100 payments, 25 audit entries, and the riders list had
 * no limit at all. A limit silently hides rows, and the operator has no way to
 * tell a short list from a truncated one.
 *
 * The page lives in the query string rather than in component state, so a
 * particular page can be linked, reloaded and shared, and so the server
 * component can read it and fetch the right range.
 */
export function Pagination({
  page,
  pageSize,
  total,
}: {
  page: number;
  pageSize: number;
  total: number;
}) {
  const router = useRouter();
  const pathname = usePathname();
  const params = useSearchParams();

  const pages = Math.max(1, Math.ceil(total / pageSize));
  if (total <= pageSize) {
    return (
      <p className="mt-4 text-xs text-text-tertiary">
        {total} {total === 1 ? 'entry' : 'entries'}
      </p>
    );
  }

  const go = (next: number) => {
    const query = new URLSearchParams(params.toString());
    // Page one is the default, so it does not need to be in the URL.
    if (next <= 1) query.delete('page');
    else query.set('page', String(next));
    const search = query.toString();
    router.push(search ? `${pathname}?${search}` : pathname);
  };

  const first = (page - 1) * pageSize + 1;
  const last = Math.min(page * pageSize, total);

  return (
    <div className="mt-4 flex items-center justify-between gap-4">
      <p className="text-xs text-text-tertiary">
        {first} to {last} of {total}
      </p>
      <div className="flex items-center gap-2">
        <Button size="sm" disabled={page <= 1} onClick={() => go(page - 1)}>
          Previous
        </Button>
        <span className="text-xs text-text-secondary">
          Page {page} of {pages}
        </span>
        <Button size="sm" disabled={page >= pages} onClick={() => go(page + 1)}>
          Next
        </Button>
      </div>
    </div>
  );
}
