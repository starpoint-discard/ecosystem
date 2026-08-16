'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';

import { createClient } from '@/shared/supabase/client';
import type { RiderStatus } from '@/shared/types';

/**
 * Approve or reject a rider.
 *
 * Calls `review_rider`, which writes the decision, records who made it in the
 * audit log and notifies the rider, all in one transaction. Doing this as three
 * separate table writes from here would leave gaps where a rider is approved
 * but never told, or approved with no name against the decision.
 */
export function ReviewRiderButtons({
  riderId,
  currentStatus,
}: {
  riderId: string;
  currentStatus?: RiderStatus;
}) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function review(approve: boolean) {
    const reason = approve
      ? null
      : window.prompt('Why is this application not approved? The rider will see this.');
    // A null prompt means the operator cancelled, which is not a rejection.
    if (!approve && reason === null) return;

    setBusy(true);
    setError(null);

    const { error: rpcError } = await createClient().rpc('review_rider', {
      p_rider_id: riderId,
      p_approve: approve,
      p_reason: reason,
    });

    setBusy(false);
    if (rpcError) {
      setError(rpcError.message);
      return;
    }
    router.refresh();
  }

  if (currentStatus === 'approved') {
    return (
      <button
        type="button"
        disabled={busy}
        onClick={() => review(false)}
        className="rounded-[9px] border border-[var(--spd-color-danger)] px-2 py-1 text-xs text-[var(--spd-color-danger)] disabled:opacity-50"
      >
        Revoke
      </button>
    );
  }

  return (
    <div className="flex flex-col gap-1">
      <div className="flex gap-2">
        <button
          type="button"
          disabled={busy}
          onClick={() => review(true)}
          className="rounded-[9px] bg-[var(--spd-color-success)] px-2 py-1 text-xs font-semibold text-[var(--spd-color-background)] disabled:opacity-50"
        >
          Approve
        </button>
        {currentStatus !== 'rejected' && (
          <button
            type="button"
            disabled={busy}
            onClick={() => review(false)}
            className="rounded-[9px] border border-[var(--spd-color-danger)] px-2 py-1 text-xs text-[var(--spd-color-danger)] disabled:opacity-50"
          >
            Reject
          </button>
        )}
      </div>
      {error && <span className="text-xs text-[var(--spd-color-danger)]">{error}</span>}
    </div>
  );
}
