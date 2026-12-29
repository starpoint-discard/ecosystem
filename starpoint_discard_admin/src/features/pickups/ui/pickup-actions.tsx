'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';

import { createClient } from '@/shared/supabase/client';
import { Button, Field, Select } from '@/shared/ui/controls';
import { ConfirmDialog, Dialog, PromptDialog } from '@/shared/ui/dialog';

/** The transitions the trigger will accept from each state. */
const NEXT_STATUS: Record<string, string[]> = {
  pending: ['claimed', 'cancelled'],
  claimed: ['en_route', 'pending', 'cancelled', 'failed'],
  en_route: ['arrived', 'cancelled', 'failed'],
  arrived: ['collecting', 'failed'],
  collecting: ['completed', 'failed'],
};

/**
 * Everything operations can do to a live pickup.
 *
 * None of this existed. `cancel_pickup` has been in the database since the
 * first slice and no button ever called it, so a customer asking to cancel had
 * to be told to do it themselves, and a job stuck on an unresponsive rider
 * could not be moved at all.
 *
 * Status changes go through the ordinary table update rather than a new RPC,
 * because `enforce_pickup_transition` already refuses an illegal edge and
 * writes the audit row. Offering only the legal next states keeps the interface
 * honest about that rather than letting someone pick one and read an error.
 */
export function PickupActions({
  pickupId,
  status,
  riderId,
  discount,
  riders,
}: {
  pickupId: string;
  status: string;
  riderId: string | null;
  discount: number;
  riders: Array<{ id: string; name: string }>;
}) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [cancelling, setCancelling] = useState(false);
  const [discounting, setDiscounting] = useState(false);
  const [assigning, setAssigning] = useState(false);
  const [deleting, setDeleting] = useState(false);
  const [nextRider, setNextRider] = useState(riderId ?? '');

  const supabase = createClient();

  // The Supabase query builder is a thenable rather than a real Promise, so
  // this accepts PromiseLike and awaits it.
  async function run(
    work: () => PromiseLike<{ error: { message: string } | null }>,
  ) {
    setBusy(true);
    setError(null);
    const { error: failure } = await work();
    setBusy(false);
    if (failure) {
      setError(failure.message);
      throw new Error(failure.message);
    }
    router.refresh();
  }

  const allowed = NEXT_STATUS[status] ?? [];
  const settled = ['completed', 'cancelled', 'failed'].includes(status);

  return (
    <div className="space-y-3">
      <div className="flex flex-wrap gap-2">
        {allowed
          .filter((next) => next !== 'cancelled')
          .map((next) => (
            <Button
              key={next}
              size="sm"
              disabled={busy}
              onClick={() =>
                run(() =>
                  supabase.from('pickup_requests').update({ status: next }).eq('id', pickupId),
                )
              }
            >
              Move to {next.replace(/_/g, ' ')}
            </Button>
          ))}

        {!settled && (
          <Button size="sm" disabled={busy} onClick={() => setAssigning(true)}>
            {riderId ? 'Reassign rider' : 'Assign rider'}
          </Button>
        )}

        <Button size="sm" disabled={busy} onClick={() => setDiscounting(true)}>
          Adjust discount
        </Button>

        {!settled && (
          <Button size="sm" variant="danger" disabled={busy} onClick={() => setCancelling(true)}>
            Cancel pickup
          </Button>
        )}

        <Button size="sm" variant="danger" disabled={busy} onClick={() => setDeleting(true)}>
          Delete
        </Button>
      </div>

      {error && <p className="text-sm text-danger">{error}</p>}

      <PromptDialog
        open={cancelling}
        onClose={() => setCancelling(false)}
        title="Cancel this pickup"
        description="The customer is notified and any subscription allowance is handed back."
        label="Reason"
        placeholder="Customer called to cancel, duplicate booking."
        multiline
        destructive
        submitLabel="Cancel pickup"
        onSubmit={(reason) =>
          // The RPC, not a status write: it also releases the allowance and
          // records who cancelled it.
          run(async () => {
            const { error: rpcError } = await supabase.rpc('cancel_pickup', {
              p_pickup_id: pickupId,
              p_reason: reason,
            });
            return { error: rpcError };
          })
        }
      />

      <PromptDialog
        open={discounting}
        onClose={() => setDiscounting(false)}
        title="Adjust the discount"
        description="Subtracted from the total. The base and add-on prices are set by the catalogue and cannot be edited here."
        label="Discount (GHS)"
        initialValue={String(discount)}
        numeric
        onSubmit={(value) =>
          run(() =>
            supabase
              .from('pickup_requests')
              .update({ discount: Number(value) })
              .eq('id', pickupId),
          )
        }
      />

      <ConfirmDialog
        open={deleting}
        onClose={() => setDeleting(false)}
        title="Delete this pickup?"
        description="This removes the record and its history. Cancelling is almost always the right action instead, because it keeps the trail."
        confirmLabel="Delete"
        onConfirm={() =>
          run(() => supabase.from('pickup_requests').delete().eq('id', pickupId))
        }
      />

      <Dialog
        open={assigning}
        onClose={() => setAssigning(false)}
        title="Assign a rider"
        description="Only approved riders are listed. The status machine still governs what happens next."
        footer={
          <>
            <Button variant="ghost" onClick={() => setAssigning(false)}>
              Cancel
            </Button>
            <Button
              variant="primary"
              loading={busy}
              onClick={async () => {
                await run(() =>
                  supabase
                    .from('pickup_requests')
                    .update({ rider_id: nextRider || null })
                    .eq('id', pickupId),
                );
                setAssigning(false);
              }}
            >
              Assign
            </Button>
          </>
        }
      >
        <Field label="Rider">
          <Select value={nextRider} onChange={(event) => setNextRider(event.target.value)}>
            <option value="">Unassigned</option>
            {riders.map((rider) => (
              <option key={rider.id} value={rider.id}>
                {rider.name}
              </option>
            ))}
          </Select>
        </Field>
      </Dialog>
    </div>
  );
}
