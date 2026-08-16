'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';

import { createClient } from '@/shared/supabase/client';

/**
 * Triages a reported issue.
 *
 * Resolving asks for the resolution text, because the reporter sees it in the
 * app. Closing a ticket with nothing to show the person who raised it is how
 * support queues become a place complaints go to disappear.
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

  async function update(next: 'in_progress' | 'resolved') {
    let resolution: string | null = null;
    if (next === 'resolved') {
      resolution = window.prompt('What was done? The person who reported this will see it.');
      if (resolution === null) return;
    }

    setBusy(true);
    setError(null);

    const { error: updateError } = await createClient()
      .from('issue_reports')
      .update(
        next === 'resolved'
          ? { status: 'resolved', resolution, resolved_at: new Date().toISOString() }
          : { status: 'in_progress' },
      )
      .eq('id', issueId);

    setBusy(false);
    if (updateError) {
      setError(updateError.message);
      return;
    }
    router.refresh();
  }

  return (
    <div className="flex flex-col gap-1">
      <div className="flex gap-2">
        {status === 'open' && (
          <button
            type="button"
            disabled={busy}
            onClick={() => update('in_progress')}
            className="rounded-[9px] border border-white/30 px-2 py-1 text-xs disabled:opacity-50"
          >
            Take it
          </button>
        )}
        <button
          type="button"
          disabled={busy}
          onClick={() => update('resolved')}
          className="rounded-[9px] bg-[var(--spd-color-success)] px-2 py-1 text-xs font-semibold text-[var(--spd-color-background)] disabled:opacity-50"
        >
          Resolve
        </button>
      </div>
      {error && <span className="text-xs text-[var(--spd-color-danger)]">{error}</span>}
    </div>
  );
}
