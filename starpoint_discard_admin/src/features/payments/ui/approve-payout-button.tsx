'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';

import { createClient } from '@/shared/supabase/client';
import { Button } from '@/shared/ui/controls';
import { PromptDialog } from '@/shared/ui/dialog';

/**
 * Advances a rider payout.
 *
 * Approve and pay stay two steps on purpose: approving says the amount is
 * right, marking paid says the money left. Collapsing them would make the
 * record claim a transfer that had not happened.
 *
 * Rejection is new. The `rejected` status and `rejection_reason` column both
 * existed with nothing able to write them, so a payout that should not be paid
 * could only be left sitting in `requested` for ever, with the rider never told
 * why.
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
  const [rejecting, setRejecting] = useState(false);

  async function patch(values: Record<string, unknown>) {
    setBusy(true);
    setError(null);
    const { error: updateError } = await createClient()
      .from('rider_payouts')
      .update(values)
      .eq('id', payoutId);
    setBusy(false);
    if (updateError) {
      setError(updateError.message);
      throw new Error(updateError.message);
    }
    router.refresh();
  }

  if (status === 'paid' || status === 'rejected') return null;

  return (
    <div className="flex flex-col gap-1">
      <div className="flex flex-wrap gap-2">
        {status === 'requested' && (
          <Button
            size="sm"
            variant="primary"
            disabled={busy}
            onClick={() =>
              patch({ status: 'approved', approved_at: new Date().toISOString() })
            }
          >
            Approve
          </Button>
        )}
        {status === 'approved' && (
          <Button
            size="sm"
            variant="primary"
            disabled={busy}
            onClick={() => patch({ status: 'paid', paid_at: new Date().toISOString() })}
          >
            Mark paid
          </Button>
        )}
        <Button size="sm" variant="danger" disabled={busy} onClick={() => setRejecting(true)}>
          Reject
        </Button>
      </div>
      {error && <span className="text-xs text-danger">{error}</span>}

      <PromptDialog
        open={rejecting}
        onClose={() => setRejecting(false)}
        title="Reject this payout"
        description="The rider keeps the earnings; only this request is refused. Say why."
        label="Reason"
        placeholder="Bank details did not match the registered account."
        multiline
        destructive
        submitLabel="Reject"
        onSubmit={(reason) => patch({ status: 'rejected', rejection_reason: reason })}
      />
    </div>
  );
}
