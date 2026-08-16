'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';

import { createClient } from '@/shared/supabase/client';

/**
 * Changes one price.
 *
 * The write goes through the catalogue tables, which only an admin may update.
 * A customer attempting the same call is refused by row level security, so this
 * button is convenience rather than the security boundary.
 */
export function EditPriceButton({
  table,
  id,
  column,
  current,
  label,
}: {
  table: string;
  id: string;
  column: string;
  current: number;
  label: string;
}) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function edit() {
    const input = window.prompt(`New value for ${label}`, String(current));
    if (input === null) return;

    const value = Number(input);
    if (!Number.isFinite(value) || value < 0) {
      setError('Enter a number of zero or more.');
      return;
    }

    setBusy(true);
    setError(null);

    const { error: updateError } = await createClient()
      .from(table)
      .update({ [column]: value })
      .eq('id', id);

    setBusy(false);
    if (updateError) {
      setError(updateError.message);
      return;
    }
    router.refresh();
  }

  return (
    <div className="flex flex-col gap-1">
      <button
        type="button"
        disabled={busy}
        onClick={edit}
        className="rounded-[9px] border border-white/30 px-2 py-1 text-xs disabled:opacity-50"
      >
        Edit
      </button>
      {error && <span className="text-xs text-[var(--spd-color-danger)]">{error}</span>}
    </div>
  );
}
