'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';

import { createClient } from '@/shared/supabase/client';

/**
 * Moves a payout along: requested to approved, approved to paid.
 *
 * Deliberately two steps rather than one. Approving says the amount is right;
 * marking paid says the money actually left. Collapsing them would make the
 * record claim a transfer happened before anyone had made it.
 */
export function ApprovePayoutButton({
  payoutId,
  status,
}: {
  payoutId: string;
  status: string;
}) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const next = status === 'requested' ? 'approved' : status === 'approved' ? 'paid' : null;
  if (!next) return null;

  async function advance() {
    setBusy(true);
    setError(null);

    const now = new Date().toISOString();
    const { error: updateError } = await createClient()
      .from('rider_payouts')
      .update(
        next === 'approved'
          ? { status: 'approved', approved_at: now }
          : { status: 'paid', paid_at: now },
      )
      .eq('id', payoutId);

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
        onClick={advance}
        className="rounded-[9px] bg-[var(--spd-color-success)] px-2 py-1 text-xs font-semibold text-[var(--spd-color-background)] disabled:opacity-50"
      >
        {next === 'approved' ? 'Approve' : 'Mark paid'}
      </button>
      {error && <span className="text-xs text-[var(--spd-color-danger)]">{error}</span>}
    </div>
  );
}
