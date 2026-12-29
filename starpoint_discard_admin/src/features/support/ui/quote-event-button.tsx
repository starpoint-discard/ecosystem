'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';

import { createClient } from '@/shared/supabase/client';
import { Button } from '@/shared/ui/controls';
import { PromptDialog } from '@/shared/ui/dialog';

/**
 * Prices an event plan request and moves it along.
 *
 * This was the sharpest hole in the console. The database has a guard trigger
 * written specifically to reserve `quoted_price`, `admin_notes` and the status
 * progression for administrators, and an `event_quote` email template sits
 * built and unused, yet the only thing this screen could do was render the
 * words "Not quoted". Every event enquiry was a dead end.
 *
 * Quoting does not confirm the booking: it moves the request to `quoted` and
 * the customer decides. Confirming is a separate step, so the record never
 * claims an agreement that has not happened.
 */
export function QuoteEventButton({
  eventId,
  status,
  quotedPrice,
}: {
  eventId: string;
  status: string;
  quotedPrice: number | null;
}) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [quoting, setQuoting] = useState(false);
  const [noting, setNoting] = useState(false);

  async function patch(values: Record<string, unknown>) {
    setBusy(true);
    setError(null);
    const { error: updateError } = await createClient()
      .from('event_plans')
      .update(values)
      .eq('id', eventId);
    setBusy(false);
    if (updateError) {
      setError(updateError.message);
      throw new Error(updateError.message);
    }
    router.refresh();
  }

  const settled = status === 'completed' || status === 'cancelled';

  return (
    <div className="flex flex-col gap-1">
      <div className="flex flex-wrap gap-2">
        {!settled && (
          <Button size="sm" variant="primary" disabled={busy} onClick={() => setQuoting(true)}>
            {quotedPrice == null ? 'Quote' : 'Requote'}
          </Button>
        )}
        {status === 'quoted' && (
          <Button size="sm" disabled={busy} onClick={() => patch({ status: 'confirmed' })}>
            Mark confirmed
          </Button>
        )}
        {status === 'confirmed' && (
          <Button size="sm" disabled={busy} onClick={() => patch({ status: 'completed' })}>
            Mark completed
          </Button>
        )}
        {!settled && (
          <Button size="sm" disabled={busy} onClick={() => setNoting(true)}>
            Note
          </Button>
        )}
        {!settled && (
          <Button
            size="sm"
            variant="danger"
            disabled={busy}
            onClick={() => patch({ status: 'cancelled' })}
          >
            Cancel
          </Button>
        )}
      </div>
      {error && <span className="text-xs text-danger">{error}</span>}

      <PromptDialog
        open={quoting}
        onClose={() => setQuoting(false)}
        title="Quote this event"
        description="The customer sees this figure and decides. It does not confirm the booking."
        label="Quoted price (GHS)"
        initialValue={quotedPrice == null ? '' : String(quotedPrice)}
        numeric
        submitLabel="Send quote"
        onSubmit={(value) =>
          patch({ quoted_price: Number(value), status: 'quoted' })
        }
      />

      <PromptDialog
        open={noting}
        onClose={() => setNoting(false)}
        title="Internal note"
        description="Kept on the record for whoever picks this up next. The customer does not see it."
        label="Note"
        multiline
        onSubmit={(admin_notes) => patch({ admin_notes })}
      />
    </div>
  );
}
