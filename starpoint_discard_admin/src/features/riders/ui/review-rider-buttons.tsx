'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';

import { createClient } from '@/shared/supabase/client';
import type { RiderStatus } from '@/shared/types';
import { Button } from '@/shared/ui/controls';
import { PromptDialog } from '@/shared/ui/dialog';

/**
 * Moves a rider between states.
 *
 * Calls `set_rider_status`, which writes the decision, records who made it in
 * the audit log and notifies the rider in one transaction. Doing it as separate
 * table writes would leave gaps where a rider is suspended but never told, or
 * approved with no name against the decision.
 *
 * Two states were previously unreachable from here. `in_review` existed in the
 * enum with nothing able to set it, so a rider whose documents were being
 * checked looked identical to one nobody had looked at. `suspended` was worse:
 * taking a rider off the road could only be done by rejecting them, which reads
 * as "your application failed" and loses the distinction between never approved
 * and approved then suspended.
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
  const [prompt, setPrompt] = useState<{
    status: RiderStatus;
    title: string;
    label: string;
    description: string;
  } | null>(null);

  async function setStatus(status: RiderStatus, reason?: string) {
    setBusy(true);
    setError(null);
    const { error: rpcError } = await createClient().rpc('set_rider_status', {
      p_rider_id: riderId,
      p_status: status,
      p_reason: reason ?? null,
    });
    setBusy(false);
    if (rpcError) {
      setError(rpcError.message);
      throw new Error(rpcError.message);
    }
    router.refresh();
  }

  const approved = currentStatus === 'approved';

  return (
    <div className="flex flex-col gap-1">
      <div className="flex flex-wrap gap-2">
        {!approved && (
          <Button size="sm" variant="primary" disabled={busy} onClick={() => setStatus('approved')}>
            Approve
          </Button>
        )}

        {currentStatus !== 'in_review' && !approved && (
          <Button size="sm" disabled={busy} onClick={() => setStatus('in_review')}>
            Mark in review
          </Button>
        )}

        {approved && (
          <Button
            size="sm"
            variant="danger"
            disabled={busy}
            onClick={() =>
              setPrompt({
                status: 'suspended',
                title: 'Suspend this rider',
                label: 'Reason',
                description:
                  'They are taken offline immediately and told why. Use this for an approved rider, not a failed application.',
              })
            }
          >
            Suspend
          </Button>
        )}

        {!approved && currentStatus !== 'rejected' && (
          <Button
            size="sm"
            variant="danger"
            disabled={busy}
            onClick={() =>
              setPrompt({
                status: 'rejected',
                title: 'Reject this application',
                label: 'Reason',
                description: 'The rider sees this, so say what would need to change.',
              })
            }
          >
            Reject
          </Button>
        )}
      </div>

      {error && <span className="text-xs text-danger">{error}</span>}

      <PromptDialog
        open={prompt !== null}
        onClose={() => setPrompt(null)}
        title={prompt?.title ?? ''}
        description={prompt?.description}
        label={prompt?.label ?? 'Reason'}
        placeholder="Explain in a sentence"
        multiline
        destructive
        submitLabel="Confirm"
        onSubmit={async (reason) => {
          if (prompt) await setStatus(prompt.status, reason);
        }}
      />
    </div>
  );
}
