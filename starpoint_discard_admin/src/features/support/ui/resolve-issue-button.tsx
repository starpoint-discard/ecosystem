'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';

import { createClient } from '@/shared/supabase/client';
import { Button } from '@/shared/ui/controls';
import { PromptDialog } from '@/shared/ui/dialog';

/**
 * Triages a reported issue.
 *
 * Resolving asks for the resolution text, because the reporter sees it in the
 * app. Closing a ticket with nothing to show the person who raised it is how
 * support queues become a place complaints go to disappear.
 *
 * `closed` is reachable here for the first time. It exists in the issue_status
 * enum and nothing could set it, so a report that needed no action had to be
 * marked resolved with a fabricated resolution, or left open for ever.
 */
export function ResolveIssueButton({
  issueId,
  status,
}: {
  issueId: string;
  status: string;
}) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [resolving, setResolving] = useState(false);

  async function patch(values: Record<string, unknown>) {
    setBusy(true);
    setError(null);
    const { error: updateError } = await createClient()
      .from('issue_reports')
      .update(values)
      .eq('id', issueId);
    setBusy(false);
    if (updateError) {
      setError(updateError.message);
      throw new Error(updateError.message);
    }
    router.refresh();
  }

  const done = status === 'resolved' || status === 'closed';

  return (
    <div className="flex flex-col gap-1">
      <div className="flex flex-wrap gap-2">
        {status === 'open' && (
          <Button size="sm" disabled={busy} onClick={() => patch({ status: 'in_progress' })}>
            Take it
          </Button>
        )}
        {!done && (
          <Button size="sm" variant="primary" disabled={busy} onClick={() => setResolving(true)}>
            Resolve
          </Button>
        )}
        {status === 'resolved' && (
          <Button size="sm" disabled={busy} onClick={() => patch({ status: 'closed' })}>
            Close
          </Button>
        )}
      </div>
      {error && <span className="text-xs text-danger">{error}</span>}

      <PromptDialog
        open={resolving}
        onClose={() => setResolving(false)}
        title="Resolve this report"
        description="The person who reported it sees exactly what you write here."
        label="What was done"
        placeholder="We collected the missed bin the same evening and refunded the booking."
        multiline
        submitLabel="Resolve"
        onSubmit={(resolution) =>
          patch({
            status: 'resolved',
            resolution,
            resolved_at: new Date().toISOString(),
          })
        }
      />
    </div>
  );
}
